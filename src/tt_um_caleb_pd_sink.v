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
    // DIP bits ui[7:0] are held stable before APPLY and until ACK. A single
    // debouncer synchronizes APPLY; changing DIP bits alone does not request PD.
    wire apply_press,apply_level;
    button_debounce #(.DEBOUNCE_MS(DEBOUNCE_MS)) apply_button (
        .clk(clk),.rst(rst),.tick_ms(tick_ms),.button(uio_in[2]),
        .press(apply_press),.stable(apply_level));
    wire [7:0] requested_volts=ui_in;
    wire requested_pps=uio_in[6];
    wire host_ready,request_accepted;
    reg boot_pending,request_enabled,rejected;
    wire ack=apply_level && !apply_press;
    wire request_event=apply_press || (boot_pending && host_ready);
    wire set_voltage=request_event && host_ready && requested_volts!=0;

    wire scl_low,sda_low,attached,host_fault;
    wire [4:0] capabilities;
    wire selected_pps,selected_avs;
    wire contract_valid,busy;
    husb238a_control #(.CLK_HZ(CLK_HZ),.I2C_HZ(I2C_HZ),.STARTUP_MS(STARTUP_MS),
        .POLL_MS(POLL_MS),.TIMEOUT_MS(TIMEOUT_MS)) host (
        .clk(clk),.rst(rst),.tick_ms(tick_ms),
        .set_voltage(set_voltage),.requested_volts(requested_volts),.requested_pps(requested_pps),
        .scl_in(uio_in[0]),.sda_in(uio_in[1]),.scl_low(scl_low),.sda_low(sda_low),
        .attached(attached),.error(host_fault),.contract_valid(contract_valid),
        .selected_pps(selected_pps),.selected_avs(selected_avs),
        .request_accepted(request_accepted),
        .busy(busy),.capabilities(capabilities));

    // FAULT_N must have an external pull-up. Reset/deselection always drops LOAD_EN.
    reg [1:0] fault_sync,pd_fault_sync;
    reg fault_latched;
    always @(posedge clk) begin
        fault_sync<={fault_sync[0],uio_in[3]};
        pd_fault_sync<={pd_fault_sync[0],uio_in[5]};
        if(rst) begin fault_sync<=0; pd_fault_sync<=0; fault_latched<=0; end
        else if(!attached) fault_latched<=0;
        else if(!fault_sync[1] || (contract_valid && pd_fault_sync[1])) fault_latched<=1;
    end
    wire error=host_fault || fault_latched;
    assign host_ready=ena && rst_n && contract_valid && attached && !error && uio_in[3] && !uio_in[5];
    // Arm only after request_enabled and the qualified rail have overlapped
    // for a clock. Initial capture cannot enable the old startup rail through
    // skew between the request-enable and contract-valid register outputs.
    reg load_qualified;
    always @(posedge clk)
        if(rst) load_qualified<=0;
        else load_qualified<=request_enabled && host_ready;
    wire load_enable=load_qualified && request_enabled && host_ready;
    always @(posedge clk) begin
        if(rst) begin boot_pending<=1; request_enabled<=0; rejected<=0; end
        else begin
            if(!attached) begin boot_pending<=1; request_enabled<=0; end
            else begin
                if(request_event && host_ready) boot_pending<=0;
                // OFF, invalid and busy requests all leave the load off. A
                // valid identical target can enable an already-qualified rail.
                if(request_event) request_enabled<=request_accepted;
            end
            if(request_event) rejected<=requested_volts!=0 && !request_accepted;
        end
    end

    // Status replaces the former integer-voltage byte. Fine PPS targets are
    // visible on the DIP bank; verify actual voltage with external instruments.
    assign uo_out=(ena && rst_n) ? {attached,load_enable,
        (selected_avs && load_enable),(selected_pps && load_enable),
        (!contract_valid && !error),error,rejected,host_ready} : 8'b0;
    assign uio_out={ack,2'b00,load_enable,4'b0000};
    assign uio_oe=(ena && rst_n) ? {1'b1,2'b00,1'b1,2'b00,sda_low,scl_low} : 8'b0;
    wire unused=&{uio_in[7],uio_in[4],busy,capabilities,1'b0};
endmodule
