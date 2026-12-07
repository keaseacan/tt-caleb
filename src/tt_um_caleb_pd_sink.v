`default_nettype none
module tt_um_caleb_pd_sink #(
    parameter integer CLK_HZ=10000000,
    parameter integer I2C_HZ=100000,
    parameter integer STARTUP_MS=20,
    parameter integer DEBOUNCE_MS=20,
    parameter integer POLL_MS=10,
    parameter integer TIMEOUT_MS=1200
)(
    input wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input wire ena, clk, rst_n
);
    wire rst=!rst_n || !ena;
    localparam integer TICK_DIV=(CLK_HZ>=1000) ? CLK_HZ/1000 : 1;
    localparam integer W=(TICK_DIV>1) ? $clog2(TICK_DIV) : 1;
    localparam integer TICK_LAST=TICK_DIV-1;
    reg [W-1:0] prescale;
    wire tick_ms=prescale==TICK_LAST[W-1:0];
    always @(posedge clk)
        if(rst || tick_ms) prescale<=0;
        else prescale<=prescale+1'b1;
    wire up_press,down_press;
    button_debounce #(.DEBOUNCE_MS(DEBOUNCE_MS)) up_button (
        .clk(clk),.rst(rst),.tick_ms(tick_ms),.button(ui_in[0]),.press(up_press));
    button_debounce #(.DEBOUNCE_MS(DEBOUNCE_MS)) down_button (
        .clk(clk),.rst(rst),.tick_ms(tick_ms),.button(ui_in[1]),.press(down_press));

    wire scl_low,sda_low,attached,host_fault;
    wire [4:0] capabilities;
    wire [2:0] selected;
    wire [4:0] selected_volts;
    wire selected_avs;
    wire contract_valid,busy;
    husb238a_control #(.CLK_HZ(CLK_HZ),.I2C_HZ(I2C_HZ),.STARTUP_MS(STARTUP_MS),
        .POLL_MS(POLL_MS),.TIMEOUT_MS(TIMEOUT_MS)) host (
        .clk(clk),.rst(rst),.tick_ms(tick_ms),
        .up_press(up_press),.down_press(down_press),
        .scl_in(uio_in[0]),.sda_in(uio_in[1]),.scl_low(scl_low),.sda_low(sda_low),
        .attached(attached),.error(host_fault),.contract_valid(contract_valid),
        .selected(selected),.selected_volts(selected_volts),.selected_avs(selected_avs),
        .busy(busy),.capabilities(capabilities));

    // FAULT_N must have an external pull-up. Reset/deselection always drops LOAD_EN.
    reg [1:0] fault_sync,pd_fault_sync;
    reg fault_latched;
    always @(posedge clk) begin
        fault_sync<={fault_sync[0],uio_in[3]};
        pd_fault_sync<={pd_fault_sync[0],ui_in[2]};
        if(rst) begin fault_sync<=0; pd_fault_sync<=0; fault_latched<=0; end
        else if(!attached) fault_latched<=0;
        else if(!fault_sync[1] || (contract_valid && pd_fault_sync[1])) fault_latched<=1;
    end
    wire error=host_fault || fault_latched;
    wire load_enable=ena && rst_n && contract_valid && attached && !error && uio_in[3] && !ui_in[2];

    // Compact parallel readout: integer volts, AVS, error, waiting.
    // Voltage and AVS fields are valid only while the qualified load is enabled.
    assign uo_out=(ena && rst_n) ? {(!contract_valid && !error),error,
        (selected_avs && load_enable),(load_enable ? selected_volts : 5'd0)} : 8'b0;
    assign uio_out={2'b00,load_enable,load_enable,4'b0000};
    assign uio_oe=(ena && rst_n) ? {2'b00,2'b11,2'b00,sda_low,scl_low} : 8'b0;
    wire unused=&{ui_in[7:3],uio_in[7:4],uio_in[2],busy,capabilities,selected,1'b0};
endmodule
