`default_nettype none
// HUSB238A register host. This is the A variant (0x42), not HUSB238 (0x08).
// Candidate: fixed SPR offers, plus 3.3..21 V PPS at a requested 1 A.
// The external device executes USB-PD, cable discovery and EPR keep-alive.
module husb238a_control #(
    parameter integer CLK_HZ=10000000,
    parameter integer I2C_HZ=100000,
    parameter integer STARTUP_MS=20,
    parameter integer POLL_MS=10,
    parameter integer TIMEOUT_MS=1200
)(
    input wire clk,rst,tick_ms,set_voltage,
    input wire [7:0] requested_volts,
    input wire requested_pps,
    input wire scl_in,sda_in,
    output wire scl_low,sda_low,
    output reg attached,contract_valid,error,
    output wire selected_pps,
    output wire request_accepted,
    output wire busy,
    output reg [4:0] capabilities
);
    localparam BOOT=0,CONFIG=1,IDLE=2,POLL=3,VBUS=4,EVALUATE=5,
        SELECT=6,COMMAND=7,FAILED=8,EXIT_EPR=9,PPS_LOW=10,PPS_CURRENT=11,CLEAR_GO=12;
    (* fsm_encoding="binary" *) reg [3:0] state;
    reg [2:0] goal;
    reg [3:0] poll_step;
    wire [2:0] config_step=poll_step[2:0]; // Initialization and polling do not overlap.
    reg [10:0] timer;
    reg [3:0] poll_age;
    reg launched,bus_go,pending,waiting,stable_sample;
    reg ams_busy,thermal_fault,pd_comm,device_fault;
    reg contract_match,contract_avs,current_good;
    reg epr_mode,goal_pps,go_complete,exit_requested;
    reg [2:0] pps_good;
    reg [7:0] pps_goal; // Requested voltage in 100 mV units.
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
        state==SELECT || state==COMMAND || state==EXIT_EPR ||
        state==PPS_LOW || state==CLEAR_GO || state==PPS_CURRENT;
    wire pps_active=goal_pps && !epr_mode;
    wire [7:0] pps_offset=pps_goal-8'd30;
    wire [9:0] pps_voltage_code={pps_offset,2'b00}+{2'b00,pps_offset};
    assign selected_pps=goal_pps;
    // These summary fields are rounded bins, not raw APDO endpoints. A
    // matching fresh PD-completion event is also required after every request.
    function pps_range_ok;
        input [1:0] maximum,minimum;
        begin
            pps_range_ok=minimum!=3 && pps_goal>=(minimum==2 ? 8'd50 : 8'd33);
            case(maximum)
                0: pps_range_ok=pps_range_ok && pps_goal<=59;
                1: pps_range_ok=pps_range_ok && pps_goal<=110;
                2: pps_range_ok=pps_range_ok && pps_goal<=160;
                3: pps_range_ok=pps_range_ok && pps_goal<=210;
            endcase
        end
    endfunction
    wire [2:0] pps_eligible={
        pps_good[2] && pps_range_ok(read_data[3:2],read_data[1:0]),
        pps_good[1] && pps_range_ok(read_data[5:4],read_data[1:0]),
        pps_good[0] && pps_range_ok(read_data[7:6],read_data[1:0])};
    assign busy=!contract_valid && !error;
    always @* begin
        address=0; write_data=0; reading=0;
        case(state)
            CONFIG: case(config_step)
                0: begin address=8'h0d; write_data=8'h00; end
                1: begin address=8'h0e; write_data=8'h24; end
                2: begin address=8'h0f; write_data=8'h47; end // PPS, 3.3 V minimum; no AVS.
                3: begin address=8'h21; write_data=8'd21; end // 21 W SPR sink PDP.
                4: begin address=8'h19; write_data=8'h08; end
                5: begin address=8'h02; write_data=8'h0b; end
                default: begin address=8'h09; write_data=8'h0f; end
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
                    9: address=8'h72;
                    10: address=8'h73;
                    11: address=8'h74;
                    12: address=8'h75;
                    default: address=8'h09;
                endcase
            end
            VBUS: begin address=8'h87; reading=1; end
            SELECT: begin
                address=8'h19;
                write_data=pps_active ? {1'b0,(4'd6+{1'b0,goal}),1'b0,pps_voltage_code[9:8]} :
                    {2'b00,(goal+3'd1),3'b000};
            end
            CLEAR_GO: begin address=8'h09; write_data=8'h05; end
            PPS_CURRENT: begin address=8'h1b; write_data=8'd20; end
            COMMAND: begin address=8'h18; write_data=8'h01; end
            EXIT_EPR: begin address=8'h18; write_data=8'h1a; end
            PPS_LOW: begin address=8'h1a; write_data=pps_voltage_code[7:0]; end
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
    wire fixed_request_usable=!requested_pps && requested_is_fixed && capabilities[requested_fixed];
    wire pps_request_usable=requested_pps && requested_volts>=33 && requested_volts<=210 && pps_good!=0;
    wire request_is_same=fixed_request_usable ? (!goal_pps && goal==requested_fixed) :
        (pps_goal==requested_volts && goal_pps);
    assign request_accepted=set_voltage && attached && contract_valid && !error &&
        (fixed_request_usable || pps_request_usable);
    reg voltage_good;
    wire [10:0] pps_adc_bias={1'b0,measured_voltage,2'b00}+{3'b000,measured_voltage}+11'd15;
    wire [10:0] pps_adc_target={1'b0,pps_goal,2'b00};
    wire [10:0] pps_adc_difference=pps_adc_bias-pps_adc_target;
    always @* if(goal_pps && !epr_mode) begin
        // ADC is 125 mV/count: this checks a coarse +/-375 mV envelope.
        // The fresh PD-completion event distinguishes neighboring requests.
        // A negative difference wraps above 30; physical ranges cannot wrap
        // a positive outlier back into this interval.
        voltage_good=pps_adc_difference<=11'd30;
    end else case(goal) // Fixed-PDO ADC windows are approximately +/-5%.
        0: voltage_good=measured_voltage>=38 && measured_voltage<=42;
        1: voltage_good=measured_voltage>=69 && measured_voltage<=75;
        2: voltage_good=measured_voltage>=92 && measured_voltage<=100;
        3: voltage_good=measured_voltage>=114 && measured_voltage<=126;
        4: voltage_good=measured_voltage>=152 && measured_voltage<=168;
        default: voltage_good=0;
    endcase
    wire confirmed=attached && pd_comm && !ams_busy && !thermal_fault &&
        !device_fault && (!goal_pps || go_complete) && current_good && voltage_good && contract_match &&
        !epr_mode;
    always @(posedge clk) begin
        bus_go<=0;
        if(rst) begin
            state<=BOOT; poll_step<=0; goal<=0;
            timer<=0; poll_age<=0; launched<=0; bus_go<=0;
            pending<=1; waiting<=0; stable_sample<=0;
            attached<=0; contract_valid<=0; error<=0; capabilities<=0;
            ams_busy<=0; thermal_fault<=0; pd_comm<=0; device_fault<=0;
            contract_match<=0; contract_avs<=0; current_good<=0; measured_voltage<=0;
            epr_mode<=0; exit_requested<=0;
            goal_pps<=0; go_complete<=0; pps_good<=0; pps_goal<=50;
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
                        contract_avs<=read_data[7:4]==13 || (read_data[7:4]>=6 && read_data[7:4]<=8);
                        contract_match<=read_data[7:4]==(pps_active ? 4'd6+{1'b0,goal} : {1'b0,(goal+3'd1)});
                    end
                    3: current_good<=read_data>=(contract_avs ? 8'd20 : 8'd25);
                    4: capabilities[0]<=read_data[7] && read_data[6:0]>=10;
                    5: capabilities[1]<=read_data[7] && read_data[6:0]>=10;
                    6: capabilities[2]<=read_data[7] && read_data[6:0]>=10;
                    7: capabilities[3]<=read_data[7] && read_data[6:0]>=10;
                    8: capabilities[4]<=read_data[7] && read_data[6:0]>=10;
                    9: pps_good[0]<=read_data[7] && read_data[6:0]>=10;
                    10: pps_good[1]<=read_data[7] && read_data[6:0]>=10;
                    11: pps_good[2]<=read_data[7] && read_data[6:0]>=10;
                    12: if(pps_active) begin
                        if(pending) begin
                            goal<=pps_eligible[0] ? 0 : pps_eligible[1] ? 1 : pps_eligible[2] ? 2 : 3;
                            stable_sample<=1; // APDO selection belongs to this target.
                        end
                        else if(goal>2 || !pps_eligible[goal]) begin error<=1; contract_valid<=0; end
                    end
                    13: begin
                        go_complete<=read_data[0];
                        if(read_data[2] && attached && (waiting || contract_valid)) begin error<=1; contract_valid<=0; end
                    end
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
                    POLL: if(poll_step==13) state<=VBUS;
                        else poll_step<=poll_step+1'b1;
                    VBUS: state<=EVALUATE;
                    SELECT: state<=CLEAR_GO;
                    CLEAR_GO: begin go_complete<=0; state<=COMMAND; end
                    PPS_CURRENT: state<=SELECT;
                    COMMAND: begin
                        // First establish an SPR PDO while still in EPR; only
                        // then may GO Exit be sent. Keep the load disconnected.
                        waiting<=!epr_mode;
                        pending<=epr_mode;
                        stable_sample<=0; state<=IDLE; poll_age<=0;
                    end
                    EXIT_EPR: begin exit_requested<=1; state<=IDLE; poll_age<=0; end
                    PPS_LOW: state<=PPS_CURRENT;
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
                        goal<=0; timer<=0; error<=0;
                        goal_pps<=0; exit_requested<=0; go_complete<=0;
                    end else if(thermal_fault || ((waiting || contract_valid) && device_fault)) begin
                        contract_valid<=0; error<=1;
                    end else if(!error) begin
                        if(pending && !ams_busy && pd_comm && capabilities!=0) begin
                            contract_valid<=0;
                            if(pps_active) begin
                                // An APPLY can arrive after the range read in
                                // an in-flight poll. Wait for a fresh selection.
                                if(stable_sample) begin
                                    stable_sample<=0;
                                    if(goal>2) error<=1;
                                    else state<=PPS_LOW;
                                end
                            end else if(epr_mode) begin
                                stable_sample<=0;
                                if(!capabilities[goal]) begin
                                    goal<=lowest; state<=SELECT;
                                end else if(!contract_match || !current_good || !voltage_good) begin
                                    state<=SELECT;
                                end else if(!exit_requested) state<=EXIT_EPR;
                            end else begin
                                stable_sample<=0;
                                if(!capabilities[goal]) goal<=lowest;
                                state<=SELECT; exit_requested<=0;
                            end
                        end else if(waiting && confirmed) begin
                            if(stable_sample) begin
                                contract_valid<=1; waiting<=0; timer<=0;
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
                // The mode pin explicitly distinguishes PPS from fixed PDOs.
                if(fixed_request_usable) begin goal_pps<=0; goal<=requested_fixed; end
                else begin
                    goal_pps<=1;
                    pps_goal<=requested_volts; goal<=0;
                end
                // Cached match belongs to the old goal. Invalidate it before
                // evaluating an EPR-to-fixed transition at a nearby voltage.
                contract_match<=0; go_complete<=0;
                pending<=1; waiting<=0; stable_sample<=0; contract_valid<=0; timer<=0;
            end
        end
    end
    wire unused=&{index,read_index,read_data[6:5],read_data[3:2],1'b0};
endmodule
