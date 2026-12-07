`default_nettype none
// HUSB238A register host. This is the A variant (0x42), not HUSB238 (0x08).
// Candidate: fixed SPR offers, plus 15..28 V EPR AVS at a requested 1 A.
// The external device executes USB-PD, cable discovery and EPR keep-alive.
module husb238a_control #(
    parameter integer CLK_HZ=10000000,
    parameter integer I2C_HZ=100000,
    parameter integer STARTUP_MS=20,
    parameter integer POLL_MS=10,
    parameter integer TIMEOUT_MS=1200
)(
    input wire clk,rst,tick_ms,set_voltage,
    input wire [4:0] requested_volts,
    input wire scl_in,sda_in,
    output wire scl_low,sda_low,
    output reg attached,contract_valid,error,
    output reg [2:0] selected,
    output wire [4:0] selected_volts,
    output wire selected_avs,
    output wire request_accepted,
    output wire busy,
    output reg [4:0] capabilities
);
    localparam BOOT=0,CONFIG=1,IDLE=2,POLL=3,VBUS=4,EVALUATE=5,
        SELECT=6,COMMAND=7,FAILED=8,ENTER_EPR=9,GET_EPR=10,
        EXIT_EPR=11,AVS_LOW=12,AVS_HIGH=13;
    (* fsm_encoding="binary" *) reg [3:0] state;
    reg [2:0] goal;
    reg [3:0] poll_step;
    wire [2:0] config_step=poll_step[2:0]; // Initialization and polling do not overlap.
    reg [10:0] timer;
    reg [3:0] poll_age;
    reg launched,bus_go,pending,waiting,stable_sample;
    reg ams_busy,thermal_fault,pd_comm,device_fault;
    reg contract_match,contract_avs,current_good;
    reg source_epr,epr_mode,goal_avs;
    reg [1:0] epr_phase;
    wire entered_once=epr_phase==1 || epr_phase==2;
    wire caps_requested=epr_phase==2;
    wire exit_requested=epr_phase==3;
    reg [4:0] avs_goal;
    reg [1:0] avs_range;
    reg avs_power;
    reg [7:0] measured_voltage;
    wire bus_busy,bus_done,bus_error,read_valid;
    wire [5:0] index,read_index;
    wire [7:0] read_data;
    reg [7:0] address,write_data;
    reg reading;
    // Single-register reads avoid assuming an undocumented burst increment mode.
    wire [5:0] length=6'd1;
    localparam integer BOOT_LAST=STARTUP_MS-1;
    localparam integer POLL_LAST=POLL_MS-1;
    localparam integer TIMEOUT_LAST=TIMEOUT_MS-1;
    wire transaction=state==CONFIG || state==POLL || state==VBUS ||
        state==SELECT || state==COMMAND || state==ENTER_EPR ||
        state==GET_EPR || state==EXIT_EPR || state==AVS_LOW || state==AVS_HIGH;
    wire [8:0] avs_voltage_code={1'b0,avs_goal,3'b000}+{3'b000,avs_goal,1'b0};
    // Only the standard 15..28/36/48 V EPR AVS ranges are accepted. Reject
    // rounded/unknown range encodings rather than infer an unsafe endpoint.
    wire avs_usable=source_epr && avs_range!=0 && avs_power;
    function [4:0] fixed_volts;
        input [2:0] code;
        begin case(code)
            0: fixed_volts=5; 1: fixed_volts=9; 2: fixed_volts=12;
            3: fixed_volts=15; default: fixed_volts=20;
        endcase end
    endfunction
    assign selected_volts=goal_avs ? avs_goal : fixed_volts(selected);
    assign selected_avs=goal_avs;
    assign busy=!contract_valid && !error;
    always @* begin
        address=0; write_data=0; reading=0;
        case(state)
            CONFIG: case(config_step)
                0: begin address=8'h0d; write_data=8'h00; end // No HVDCP; FAULT output.
                1: begin address=8'h0e; write_data=8'h24; end // PD priority; reject DR_Swap.
                2: begin address=8'h0f; write_data=8'h0b; end // EPR AVS only; no PPS/SPR AVS.
                3: begin address=8'h21; write_data=8'd20; end // SPR sink PDP: 20 W.
                4: begin address=8'h22; write_data=8'd28; end // EPR sink PDP: 28 W.
                5: begin address=8'h19; write_data=8'h08; end // Prefer 5 V before enable.
                default: begin address=8'h02; write_data=8'h0b; end // Enable, 150 ms CC debounce.
            endcase
            POLL: begin
                reading=1;
                case(poll_step)
                    0: address=8'h63;
                    1: address=8'h64;
                    2: address=8'h67;
                    3: address=8'h68;
                    4: address=8'h6a;
                    5: address=8'h6b;
                    6: address=8'h6c;
                    7: address=8'h6d;
                    8: address=8'h6e;
                    9: address=8'h69;
                    10: address=8'h79;
                    default: address=8'h78;
                endcase
            end
            VBUS: begin address=8'h87; reading=1; end
            SELECT: begin address=8'h19; write_data=goal_avs ? 8'hf0 : {2'b00,(goal+3'd1),3'b000}; end
            COMMAND: begin address=8'h18; write_data=8'h01; end
            ENTER_EPR: begin address=8'h18; write_data=8'h19; end
            GET_EPR: begin address=8'h18; write_data=8'h18; end
            EXIT_EPR: begin address=8'h18; write_data=8'h1a; end
            AVS_LOW: begin address=8'h1e; write_data=avs_voltage_code[7:0]; end
            AVS_HIGH: begin address=8'h20; write_data={avs_voltage_code[8],7'd20}; end
            default: begin end
        endcase
    end
    i2c_register #(.CLK_HZ(CLK_HZ),.I2C_HZ(I2C_HZ),.ADDRESS(7'h42)) registers(
        .clk(clk),.rst(rst),.tick_ms(tick_ms),.go(bus_go),.read_transaction(reading),
        .register_address(address),.length(length),.write_data(write_data),
        .index(index),.read_index(read_index),.read_data(read_data),
        .read_valid(read_valid),.busy(bus_busy),.done(bus_done),.error(bus_error),
        .scl_in(scl_in),.sda_in(sda_in),.scl_low(scl_low),.sda_low(sda_low));

    integer n;
    reg [2:0] lowest,requested_fixed;
    reg requested_is_fixed;
    always @* begin
        lowest=0;
        for(n=4;n>=0;n=n-1) begin
            if(capabilities[n]) lowest=n[2:0];
        end
        requested_fixed=0; requested_is_fixed=1;
        case(requested_volts)
            5: requested_fixed=0;
            9: requested_fixed=1;
            12: requested_fixed=2;
            15: requested_fixed=3;
            20: requested_fixed=4;
            default: requested_is_fixed=0;
        endcase
    end
    wire fixed_request_usable=requested_is_fixed && capabilities[requested_fixed];
    wire avs_request_usable=requested_volts>=15 && requested_volts<=28 && source_epr;
    wire request_is_same=fixed_request_usable ? (!goal_avs && selected==requested_fixed) :
        (goal_avs && avs_goal==requested_volts);
    assign request_accepted=set_voltage && attached && contract_valid && !error &&
        (fixed_request_usable || avs_request_usable);
    reg voltage_good;
    wire [7:0] biased_adc=measured_voltage+8'd3;
    always @* if(goal_avs) begin
        // +/-375 mV: adjacent 1 V targets have non-overlapping ADC windows.
        voltage_good=avs_goal>=15 && avs_goal<=28 &&
            biased_adc[7:3]==avs_goal && biased_adc[2:0]!=7;
    end else case(goal) // Fixed-PDO ADC windows are approximately +/-5%.
        0: voltage_good=measured_voltage>=38 && measured_voltage<=42;
        1: voltage_good=measured_voltage>=69 && measured_voltage<=75;
        2: voltage_good=measured_voltage>=92 && measured_voltage<=100;
        3: voltage_good=measured_voltage>=114 && measured_voltage<=126;
        4: voltage_good=measured_voltage>=152 && measured_voltage<=168;
        default: voltage_good=0;
    endcase
    wire confirmed=attached && pd_comm && !ams_busy && !thermal_fault &&
        !device_fault && current_good && voltage_good && contract_match &&
        (goal_avs ? (epr_mode && avs_usable) : !epr_mode);
    always @(posedge clk) begin
        bus_go<=0;
        if(rst) begin
            state<=BOOT; poll_step<=0; goal<=0; selected<=0;
            timer<=0; poll_age<=0; launched<=0; bus_go<=0;
            pending<=1; waiting<=0; stable_sample<=0;
            attached<=0; contract_valid<=0; error<=0; capabilities<=0;
            ams_busy<=0; thermal_fault<=0; pd_comm<=0; device_fault<=0;
            contract_match<=0; contract_avs<=0; current_good<=0; measured_voltage<=0;
            source_epr<=0; epr_mode<=0; epr_phase<=0;
            goal_avs<=0; avs_goal<=15; avs_range<=0; avs_power<=0;
        end else begin
            if(tick_ms) begin
                if(state==BOOT || (attached && !contract_valid && !error)) begin
                    if(timer<TIMEOUT_MS[10:0]) timer<=timer+1'b1;
                end else timer<=0;
                if(poll_age<POLL_LAST[3:0]) poll_age<=poll_age+1'b1;
            end
            if(read_valid) begin
                if(state==POLL) case(poll_step)
                    0: begin attached<=read_data[0]; ams_busy<=read_data[7]; thermal_fault<=read_data[3]; epr_mode<=read_data[6]; end
                    1: begin pd_comm<=read_data[4]; device_fault<=read_data[1]; end
                    2: begin
                        contract_avs<=read_data[7:4]==13;
                        contract_match<=read_data[7:4]==(goal_avs ? 4'd13 : {1'b0,(goal+3'd1)});
                    end
                    3: current_good<=read_data>=(contract_avs ? 8'd20 : 8'd25);
                    4: capabilities[0]<=read_data[7] && read_data[6:0]>=10;
                    5: capabilities[1]<=read_data[7] && read_data[6:0]>=10;
                    6: capabilities[2]<=read_data[7] && read_data[6:0]>=10;
                    7: capabilities[3]<=read_data[7] && read_data[6:0]>=10;
                    8: capabilities[4]<=read_data[7] && read_data[6:0]>=10;
                    9: source_epr<=read_data[0];
                    10: begin
                        if(!read_data[7] || read_data[1:0]!=2) avs_range<=0;
                        else case(read_data[6:2])
                            8: avs_range<=1;
                            16: avs_range<=2;
                            28: avs_range<=3;
                            default: avs_range<=0;
                        endcase
                    end
                    // >=1 A at the advertised maximum, not just at our target.
                    11: case(avs_range)
                        1: avs_power<=read_data>=28;
                        2: avs_power<=read_data>=36;
                        3: avs_power<=read_data>=48;
                        default: avs_power<=0;
                    endcase
                    default: begin end
                endcase
                if(state==VBUS) measured_voltage<=read_data;
            end
            if(transaction && !launched && !bus_busy && !bus_go) begin bus_go<=1; launched<=1; end
            if(launched && bus_done) begin
                launched<=0;
                if(bus_error) begin state<=FAILED; error<=1; contract_valid<=0; end
                else case(state)
                    CONFIG: if(config_step==6) begin state<=IDLE; poll_age<=POLL_LAST[3:0]; end
                        else poll_step<=poll_step+1'b1;
                    POLL: if(poll_step==11) state<=VBUS;
                        else poll_step<=poll_step+1'b1;
                    VBUS: state<=EVALUATE;
                    SELECT: state<=COMMAND;
                    COMMAND: begin
                        // First establish an SPR PDO while still in EPR; only
                        // then may GO Exit be sent. Keep the load disconnected.
                        waiting<=goal_avs || !epr_mode;
                        pending<=!goal_avs && epr_mode;
                        stable_sample<=0; state<=IDLE; poll_age<=0;
                    end
                    ENTER_EPR: begin epr_phase<=1; state<=IDLE; poll_age<=0; end
                    GET_EPR: begin epr_phase<=2; state<=IDLE; poll_age<=0; end
                    EXIT_EPR: begin epr_phase<=3; state<=IDLE; poll_age<=0; end
                    AVS_LOW: state<=AVS_HIGH;
                    AVS_HIGH: state<=SELECT;
                    default: state<=IDLE;
                endcase
            end
            case(state)
                BOOT: if(timer>=BOOT_LAST[10:0]) begin state<=CONFIG; timer<=0; end
                IDLE: if(poll_age==POLL_LAST[3:0]) begin state<=POLL; poll_age<=0; poll_step<=0; end
                EVALUATE: begin
                    state<=IDLE;
                    if(!attached) begin
                        contract_valid<=0; pending<=1; waiting<=0; stable_sample<=0;
                        selected<=0; goal<=0; timer<=0; error<=0;
                        goal_avs<=0; epr_phase<=0;
                    end else if(thermal_fault || ((waiting || contract_valid) && device_fault)) begin
                        contract_valid<=0; error<=1;
                    end else if(!error) begin
                        if(goal_avs && (waiting || contract_valid) && (!epr_mode || !avs_usable)) begin
                            error<=1; contract_valid<=0;
                        end else if(pending && !ams_busy && pd_comm && capabilities!=0) begin
                            contract_valid<=0; stable_sample<=0;
                            if(goal_avs) begin
                                if(!source_epr) begin error<=1; end
                                else if(!epr_mode) begin
                                    if(!entered_once) state<=ENTER_EPR;
                                end else if(!caps_requested) state<=GET_EPR;
                                else if(avs_usable) state<=AVS_LOW;
                            end else if(epr_mode) begin
                                if(!capabilities[goal]) begin
                                    goal<=lowest; state<=SELECT;
                                end else if(!contract_match || !current_good || !voltage_good) begin
                                    state<=SELECT;
                                end else if(!exit_requested) state<=EXIT_EPR;
                            end else begin
                                if(!capabilities[goal]) goal<=lowest;
                                state<=SELECT; epr_phase<=0;
                            end
                        end else if(waiting && confirmed) begin
                            if(stable_sample) begin
                                selected<=goal; contract_valid<=1; waiting<=0; timer<=0;
                            end else stable_sample<=1;
                        end else if(!confirmed) begin
                            stable_sample<=0;
                            if(contract_valid) begin
                                contract_valid<=0; waiting<=1; timer<=0;
                            end
                        end
                        if(!contract_valid && timer>=TIMEOUT_LAST[10:0]) begin
                            contract_valid<=0; error<=1; state<=IDLE;
                        end
                    end
                end
                default: begin end
            endcase
            if(request_accepted && !request_is_same) begin
                // Prefer an advertised fixed PDO at that exact voltage. This
                // keeps 20 V available on an EPR charger with an SPR-only cable.
                if(fixed_request_usable) begin goal_avs<=0; goal<=requested_fixed; end
                else begin
                    goal_avs<=1; avs_goal<=requested_volts;
                    if(!goal_avs) epr_phase<=0;
                end
                // Cached match belongs to the old goal. Invalidate it before
                // evaluating an EPR-to-fixed transition at a nearby voltage.
                contract_match<=0;
                pending<=1; waiting<=0; stable_sample<=0; contract_valid<=0; timer<=0;
            end
        end
    end
    wire unused=&{index,read_index,read_data[6:5],read_data[3:2],1'b0};
endmodule
