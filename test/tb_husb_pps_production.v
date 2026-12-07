`timescale 1ns/1ps
`default_nettype none
// Exact production defaults and public DUT pins; reused against routed gates.
module tb_husb_pps_production;
    reg clk=0;
    always #50 clk=!clk;
    reg rst_n=0,ena=1;
    reg pps_mode=1;
    reg [7:0] pps_target=33;
    reg [7:0] ui=24<<3;
    wire [7:0] uo,uio_out,uio_oe;
    tri1 scl,sda;
    reg power_fault_n=1;
    wire [7:0] uio_in={1'b0,pps_mode,ui[2],1'b0,sda,scl,power_fault_n,ui[0]};
    assign scl=uio_oe[2] && !uio_out[2] ? 1'b0 : 1'bz;
    assign sda=uio_oe[3] && !uio_out[3] ? 1'b0 : 1'bz;
    wire load_on=uio_out[4] && uio_oe[4];
    wire [7:0] actual_volts;
    wire [15:0] requests;
    wire device_attached;
    tt_um_caleb_pd_sink dut(.ui_in(pps_target),.uo_out(uo),.uio_in(uio_in),
        .uio_out(uio_out),.uio_oe(uio_oe),.ena(ena),.clk(clk),.rst_n(rst_n));
    husb238a_model #(.CLK_HZ(10000000),.ATTACH_MS(150),.EPR_SUPPORTED(1),.PPS_SUPPORTED(1)) model(.clk(clk),
        .physical_attach(1'b1),.acknowledge(1'b1),.reject_next(1'b0),.stall(1'b0),
        .device_fault(1'b0),.thermal_fault(1'b0),.bad_adc(1'b0),.source_caps(5'b11011),
        .scl(scl),.sda(sda),.actual_volts(actual_volts),.request_count(requests),
        .device_attached(device_attached));
    task wait_pps;
        input integer code;
        integer age;
        begin
            age=0;
            while((load_on!==1 || model.actual_mv!=code*100) && age<5000000) begin @(negedge clk); age=age+1; end
            if(!load_on || model.actual_mv!=code*100 || uo[5:0]!==6'b010001) $fatal(1,"production PPS code=%0d status=%h mv=%0d",code,uo,model.actual_mv);
            $display("PPS production: %0d00 mV ready at %0t",code,$time);
        end
    endtask
    task apply_code;
        input integer code,mode,reject_expected;
        begin
            pps_mode=mode; pps_target=code; ui[7:3]=code; #1000000;
            ui[0]=1; #25000000;
            if(uio_out[7]!==1 || uo[1]!==reject_expected[0]) $fatal(1,"PPS production ACK/REJECT wrong");
            ui[0]=0; #25000000; if(uio_out[7]!==0) $fatal(1,"PPS production ACK release failed");
        end
    endtask
    integer old_requests;
    reg boot_check=1;
    initial begin
        model.fixed_completion=0;
        #2000; rst_n=1; wait_pps(33); boot_check=0;
        apply_code(81,1,0); wait_pps(81); apply_code(82,1,0); wait_pps(82);
        apply_code(110,1,0); wait_pps(110); apply_code(111,1,0); wait_pps(111);
        apply_code(210,1,0); wait_pps(210);
        if(model.registers[8'h1a]!=8'h84 || model.registers[8'h19]!=8'h3b) $fatal(1,"PPS production encoding wrong");
        old_requests=requests; apply_code(210,1,0);
        if(!load_on || requests!=old_requests) $fatal(1,"same PPS target renegotiated");
        apply_code(211,1,1); if(load_on || uo[2] || requests!=old_requests) $fatal(1,"invalid PPS accepted");
        apply_code(210,1,0); wait_pps(210); apply_code(0,1,0);
        if(load_on || !uo[0]) $fatal(1,"PPS production OFF/READY wrong");
        apply_code(209,1,0); wait_pps(209);
        apply_code(20,0,0); wait(load_on && actual_volts==20);
        if(uo[5] || uo[4]) $fatal(1,"PPS production fixed mode wrong");
        apply_code(50,1,0); wait_pps(50);
        // External controller survives ASIC reset while holding an EPR rail.
        rst_n=0; #2000;
        model.epr_mode=1; model.contract_code=13; model.actual_volts=24;
        model.actual_mv=24000; model.adc=192;
        rst_n=1; wait_pps(50);
        if(model.epr_mode || model.exit_count!=1) $fatal(1,"reset EPR exit order failed");
        power_fault_n=0; #10; if(load_on) $fatal(1,"PPS production raw fault failed");
        #5000; power_fault_n=1; #10000000;
        if(load_on || !uo[2]) $fatal(1,"PPS production fault latch failed");
        rst_n=0; #2000; rst_n=1; wait_pps(50);
        ena=0; #1000; if(uio_oe!=0 || uo!=0 || load_on) $fatal(1,"PPS production deselect failed");
        $display("PASS PPS8 production: exact 10MHz defaults, 150ms attach, 3.3/8.1/8.2/11/11.1/20.9/21V, encoding, DIP handshake, OFF/rejection, PPS/fixed, reset from EPR, fault/reset/deselection");
        $finish;
    end
    always @(negedge clk) begin
        #1;
        if(boot_check && load_on && model.actual_mv!=3300) $fatal(1,"PPS production boot pulse");
        if(load_on && (!ena || !rst_n || !power_fault_n)) $fatal(1,"PPS production raw guard");
    end
    initial begin #4000000000; $fatal(1,"PPS production watchdog"); end
    // Two-wire Pmod I2C on uio[2:3]; controls must never be driven.
    always @(negedge clk) begin
        #1;
        if((uio_oe & 8'b01100011)!==0) $fatal(1,"pinout: input pin driven");
        if(uio_out[3:2]!==0) $fatal(1,"pinout: I2C must only drive zero/release");
    end
endmodule
