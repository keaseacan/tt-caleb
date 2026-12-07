`default_nettype none
// HUSB238A register host. This is the A variant (0x42), not HUSB238 (0x08).
// Fixed 5/9/12/15/20 V only; the external device executes USB-PD messages.
module husb238a_control #(
    parameter integer CLK_HZ=10000000,
    parameter integer I2C_HZ=100000,
    parameter integer STARTUP_MS=20,
    parameter integer POLL_MS=10,
    parameter integer TIMEOUT_MS=1200
)(
    input wire clk,rst,tick_ms,up_press,down_press,
    input wire scl_in,sda_in,
    output wire scl_low,sda_low,
    output reg attached,contract_valid,error,
    output reg [2:0] selected,
    output wire busy,
    output reg [4:0] capabilities
);
    localparam BOOT=0,CONFIG=1,IDLE=2,POLL=3,VBUS=4,EVALUATE=5,
        SELECT=6,COMMAND=7,FAILED=8;
    (* fsm_encoding="binary" *) reg [3:0] state;
    reg [2:0] config_step,goal;
    reg [3:0] poll_step;
    reg [10:0] timer;
    reg [3:0] poll_age;
    reg launched,bus_go,pending,waiting,stable_sample;
    reg ams_busy,thermal_fault,pd_comm,device_fault;
    reg [3:0] contract_code;
    reg current_good;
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
        state==SELECT || state==COMMAND;
    assign busy=!contract_valid && !error;
    always @* begin
        address=0; write_data=0; reading=0;
        case(state)
            CONFIG: case(config_step)
                0: begin address=8'h0d; write_data=8'h00; end // No HVDCP; FAULT output.
                1: begin address=8'h0e; write_data=8'h24; end // PD priority; reject DR_Swap.
                2: begin address=8'h0f; write_data=8'h03; end // No PPS/AVS; sink PDO1 1.5 A.
                3: begin address=8'h19; write_data=8'h08; end // Prefer 5 V before enable.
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
                    default: address=8'h6e;
                endcase
            end
            VBUS: begin address=8'h87; reading=1; end
            SELECT: begin address=8'h19; write_data={2'b00,(goal+3'd1),3'b000}; end
            COMMAND: begin address=8'h18; write_data=8'h01; end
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
    reg [2:0] next_up,next_down,lowest;
    always @* begin
        next_up=selected; next_down=selected; lowest=0;
        for(n=4;n>=0;n=n-1) begin
            if(n>selected && capabilities[n]) next_up=n[2:0];
            if(capabilities[n]) lowest=n[2:0];
        end
        for(n=0;n<5;n=n+1)
            if(n<selected && capabilities[n]) next_down=n[2:0];
    end
    reg voltage_good;
    always @* case(goal) // ADC is 125 mV/LSB; conservative +/-5% windows.
        0: voltage_good=measured_voltage>=38 && measured_voltage<=42;
        1: voltage_good=measured_voltage>=69 && measured_voltage<=75;
        2: voltage_good=measured_voltage>=92 && measured_voltage<=100;
        3: voltage_good=measured_voltage>=114 && measured_voltage<=126;
        4: voltage_good=measured_voltage>=152 && measured_voltage<=168;
        default: voltage_good=0;
    endcase
    wire confirmed=attached && pd_comm && !ams_busy && !thermal_fault &&
        !device_fault && current_good && contract_code=={1'b0,(goal+3'd1)} && voltage_good;
    always @(posedge clk) begin
        bus_go<=0;
        if(rst) begin
            state<=BOOT; config_step<=0; poll_step<=0; goal<=0; selected<=0;
            timer<=0; poll_age<=0; launched<=0; bus_go<=0;
            pending<=1; waiting<=0; stable_sample<=0;
            attached<=0; contract_valid<=0; error<=0; capabilities<=0;
            ams_busy<=0; thermal_fault<=0; pd_comm<=0; device_fault<=0;
            contract_code<=0; current_good<=0; measured_voltage<=0;
        end else begin
            if(tick_ms) begin
                if(state==BOOT || (attached && !contract_valid && !error)) begin
                    if(timer<TIMEOUT_MS[10:0]) timer<=timer+1'b1;
                end else timer<=0;
                if(poll_age<POLL_LAST[3:0]) poll_age<=poll_age+1'b1;
            end
            if(read_valid) begin
                if(state==POLL) case(poll_step)
                    0: begin attached<=read_data[0]; ams_busy<=read_data[7]; thermal_fault<=read_data[3]; end
                    1: begin pd_comm<=read_data[4]; device_fault<=read_data[1]; end
                    2: contract_code<=read_data[7:4];
                    3: current_good<=read_data>=25; // Fixed-PDO current: >=1 A.
                    4: capabilities[0]<=read_data[7] && read_data[6:0]>=10;
                    5: capabilities[1]<=read_data[7] && read_data[6:0]>=10;
                    6: capabilities[2]<=read_data[7] && read_data[6:0]>=10;
                    7: capabilities[3]<=read_data[7] && read_data[6:0]>=10;
                    8: capabilities[4]<=read_data[7] && read_data[6:0]>=10;
                    default: begin end
                endcase
                if(state==VBUS) measured_voltage<=read_data;
            end
            if(transaction && !launched && !bus_busy && !bus_go) begin bus_go<=1; launched<=1; end
            if(launched && bus_done) begin
                launched<=0;
                if(bus_error) begin state<=FAILED; error<=1; contract_valid<=0; end
                else case(state)
                    CONFIG: if(config_step==4) begin state<=IDLE; poll_age<=POLL_LAST[3:0]; end
                        else config_step<=config_step+1'b1;
                    POLL: if(poll_step==8) state<=VBUS;
                        else poll_step<=poll_step+1'b1;
                    VBUS: state<=EVALUATE;
                    SELECT: state<=COMMAND;
                    COMMAND: begin waiting<=1; pending<=0; stable_sample<=0; state<=IDLE; poll_age<=0; end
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
                    end else if(thermal_fault || ((waiting || contract_valid) && device_fault)) begin
                        contract_valid<=0; error<=1;
                    end else if(!error) begin
                        if(pending && !ams_busy && pd_comm && capabilities!=0) begin
                            if(!capabilities[goal]) goal<=lowest;
                            contract_valid<=0; stable_sample<=0; state<=SELECT;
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
            if(contract_valid && !error && (up_press ^ down_press)) begin
                if((up_press && next_up!=selected) || (down_press && next_down!=selected)) begin
                    goal<=up_press ? next_up : next_down;
                    pending<=1; waiting<=0; stable_sample<=0; contract_valid<=0; timer<=0;
                end
            end
        end
    end
    wire unused=&{index,read_index,read_data[6:5],read_data[3:2],1'b0};
endmodule
