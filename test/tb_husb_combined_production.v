`timescale 1ns/1ps
`default_nettype none
// Exact production defaults and public DUT pins; reused against routed gates.
module tb_husb_combined_production;
    reg clk=0;
    always #50 clk=!clk;
    reg rst_n=0,ena=1;
    reg pps_mode=0;
    reg [7:0] pps_target=240;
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
    task wait_avs;
        input integer voltage;
        integer age;
        begin
            age=0;
            while((load_on!==1 || model.actual_mv!=voltage*100) && age<6000000) begin @(negedge clk); age=age+1; end
            #1;
            if(!load_on || model.actual_mv!=voltage*100 || uo[5:0]!==6'b100001 || model.contract_code!=13)
                $fatal(1,"production AVS24 no code %0d: mv=%0d status=%h epr=%b",voltage,model.actual_mv,uo,model.epr_mode);
        end
    endtask
    task wait_fixed;
        input integer voltage;
        integer age;
        begin
            age=0;
            while((load_on!==1 || model.actual_mv!=voltage*1000) && age<6000000) begin @(negedge clk); age=age+1; end
            #1;
            if(!load_on || model.actual_mv!=voltage*1000 || uo[5:0]!==6'b000001 || model.epr_mode)
                $fatal(1,"combined no fixed %0d V status=%h",voltage,uo);
        end
    endtask
    integer old_requests;
    reg boot_check=1;
    initial begin
        model.fixed_completion=0;
        #2000; rst_n=1; wait_avs(240); boot_check=0;
        if(model.registers[8'h1e]!=240 || model.registers[8'h20]!=20 || model.entry_count!=1)
            $fatal(1,"production AVS24 encoding wrong");
        old_requests=requests; apply_code(149,0,1); apply_code(241,0,1);
        if(load_on || requests!=old_requests || uo[2]) $fatal(1,"production AVS cap failed");
        apply_code(240,0,0); wait_avs(240);
        apply_code(209,1,0); wait_pps(209);
        apply_code(240,0,0); wait_avs(240);
        apply_code(150,0,0); wait_avs(150); apply_code(151,0,0); wait_avs(151);
        apply_code(199,0,0); wait_avs(199); apply_code(200,0,0); wait_avs(200);
        apply_code(201,0,0); wait_avs(201); apply_code(239,0,0); wait_avs(239);
        apply_code(240,0,0); wait_avs(240);
        apply_code(20,0,0); wait_fixed(20);
        apply_code(161,0,0); wait_avs(161); apply_code(240,0,0); wait_avs(240);
        old_requests=requests; apply_code(0,0,0);
        if(load_on || !uo[0] || requests!=old_requests) $fatal(1,"production AVS OFF failed");
        apply_code(240,0,0); wait_avs(240);
        ui[2]=1; #10; if(load_on) $fatal(1,"production AVS raw HUSB fault failed");
        #5000; ui[2]=0; #10000000;
        if(load_on || !uo[2]) $fatal(1,"production AVS fault latch failed");
        pps_mode=1; pps_target=50; rst_n=0; #2000; rst_n=1; wait_pps(50);
        if(model.epr_mode || model.exit_count!=3) $fatal(1,"production AVS reset exit wrong");
        power_fault_n=0; #10; if(load_on) $fatal(1,"production raw eFuse fault failed");
        #5000; power_fault_n=1; #10000000; if(load_on || !uo[2]) $fatal(1,"production eFuse latch failed");
        rst_n=0; #2000; rst_n=1; wait_pps(50);
        ena=0; #1000; if(uio_oe!=0 || uo!=0 || load_on) $fatal(1,"production combined deselect failed");
        $display("PASS combined production: exact10MHz/150ms attach, boot24, cap, PPS209/AVS15.0/15.1/16.1/19.9/20.0/20.1/23.9/24.0/fixed20, status, OFF, faults, reset/EPR exit and deselection");
        $finish;
    end
    always @(negedge clk) begin
        #1;
        if(boot_check && load_on && model.actual_mv!=24000) $fatal(1,"combined production boot pulse");
        if(load_on && (!ena || !rst_n || !power_fault_n || ui[2])) $fatal(1,"combined production raw guard");
        if(load_on && model.actual_mv>24000) $fatal(1,"production exceeded 24 V");
    end
    initial begin #5000000000; $fatal(1,"combined production watchdog"); end
    // Two-wire Pmod I2C on uio[2:3]; controls must never be driven.
    always @(negedge clk) begin
        #1;
        if((uio_oe & 8'b01100011)!==0) $fatal(1,"pinout: input pin driven");
        if(uio_out[3:2]!==0) $fatal(1,"pinout: I2C must only drive zero/release");
    end
endmodule
