`timescale 1ns/1ps
`default_nettype none
module tb_husb_pps;
    reg clk=0;
    always #500 clk=!clk;
    reg rst_n=0,ena=1;
    reg pps_mode=1;
    reg [7:0] pps_target=33;
    reg [7:0] ui=24<<3;
    wire [7:0] uo,uio_out,uio_oe;
    tri1 scl,sda;
    reg power_fault_n=1,physical_attach=1,acknowledge=1,reject_next=0;
    reg stall=0,device_fault=0,thermal_fault=0,bad_adc=0;
    reg [4:0] source_caps=5'b11011;
    wire [7:0] uio_in={1'b0,pps_mode,ui[2],1'b0,power_fault_n,ui[0],sda,scl};
    assign scl=uio_oe[0] && !uio_out[0] ? 1'b0 : 1'bz;
    assign sda=uio_oe[1] && !uio_out[1] ? 1'b0 : 1'bz;
    wire load_on=uio_out[4] && uio_oe[4];
    wire [7:0] actual_volts;
    wire [15:0] requests;
    wire device_attached;
    tt_um_caleb_pd_sink #(.CLK_HZ(1000000),.STARTUP_MS(2),.DEBOUNCE_MS(3),
        .POLL_MS(2),.TIMEOUT_MS(240)) dut(.ui_in(pps_target),.uo_out(uo),.uio_in(uio_in),
        .uio_out(uio_out),.uio_oe(uio_oe),.ena(ena),.clk(clk),.rst_n(rst_n));
    husb238a_model #(.EPR_SUPPORTED(1),.PPS_SUPPORTED(1)) model(.clk(clk),.physical_attach(physical_attach),
        .acknowledge(acknowledge),.reject_next(reject_next),.stall(stall),
        .device_fault(device_fault),.thermal_fault(thermal_fault),.bad_adc(bad_adc),
        .source_caps(source_caps),.scl(scl),.sda(sda),.actual_volts(actual_volts),
        .request_count(requests),.device_attached(device_attached));
    task wait_pps;
        input integer code;
        integer age;
        begin
            age=0;
            while((load_on!==1 || model.actual_mv!=code*100) && age<300000) begin @(negedge clk); age=age+1; end
            if(!load_on || model.actual_mv!=code*100 || uo[5:0]!==6'b010001)
                $fatal(1,"PPS no %0d00 mV: mv=%0d status=%h state=%0d goal=%0d err=%b",code,model.actual_mv,uo,dut.host.state,dut.host.goal,dut.host.error);
        end
    endtask
    task apply_code;
        input integer code,mode,reject_expected;
        begin
            pps_mode=mode; pps_target=code; ui[7:3]=code; #1000000;
            ui[0]=1; #6000000;
            if(uio_out[7]!==1 || uo[1]!==reject_expected[0]) $fatal(1,"PPS handshake code=%0d mode=%0d status=%h",code,mode,uo);
            ui[0]=0; #6000000;
            if(uio_out[7]!==0) $fatal(1,"PPS ACK did not release");
        end
    endtask
    task restart;
        input integer code;
        begin pps_mode=1; pps_target=code; rst_n=0; #10000; rst_n=1; wait_pps(code); end
    endtask
    task recover;
        begin
            pps_mode=1; pps_target=50; physical_attach=0; #20000000;
            if(load_on) $fatal(1,"PPS detach failed");
            physical_attach=1; wait_pps(50);
        end
    endtask
    task fail_closed;
        begin #270000000; if(load_on || !uo[2]) $fatal(1,"PPS did not fail closed status=%h",uo); end
    endtask
    integer code,old_requests;
    reg boot_check=1;
    initial begin
        model.fixed_completion=0;
        #10000; rst_n=1; wait_pps(33); boot_check=0;
        // Every 100 mV code, including the 8-bit register boundary at 8.1/8.2 V.
        for(code=34;code<=210;code=code+1) begin apply_code(code,1,0); wait_pps(code); end
        if(model.registers[8'h1a]!=8'h84 || model.registers[8'h19]!=8'h3b || model.registers[8'h1b]!=20)
            $fatal(1,"PPS 21 V encoding/APDO selection incorrect");
        old_requests=requests; apply_code(210,1,0);
        if(!load_on || requests!=old_requests) $fatal(1,"same PPS target renegotiated");
        for(code=211;code<256;code=code+1) begin apply_code(code,1,1); if(load_on || requests!=old_requests || uo[2]) $fatal(1,"invalid high PPS code"); end
        for(code=1;code<33;code=code+1) begin apply_code(code,1,1); if(load_on || requests!=old_requests || uo[2]) $fatal(1,"invalid low PPS code"); end
        apply_code(210,1,0); wait_pps(210); apply_code(0,1,0);
        if(load_on || !uo[0] || requests!=old_requests) $fatal(1,"PPS OFF/READY failed");
        apply_code(100,1,0); wait_pps(100);
        old_requests=requests; pps_target=110; #10000000;
        ui[0]=1; #100000; ui[0]=0; #4000000;
        if(requests!=old_requests || !load_on || model.actual_mv!=10000) $fatal(1,"DIP/bounce changed PPS");
        pps_target=100; ui[0]=1; #6000000; pps_target=120; #20000000;
        if(requests!=old_requests || !load_on) $fatal(1,"held APPLY recaptured PPS");
        ui[0]=0; #6000000;
        // Crucial: old and new ADC envelopes overlap, and the APDO index is
        // unchanged. A stale success interrupt must not validate rejection.
        reject_next=1; apply_code(101,1,0); fail_closed;
        if(model.actual_mv!=10000) $fatal(1,"rejected PPS changed the source");
        reject_next=0; recover;
        apply_code(20,0,0); wait(load_on && actual_volts==20);
        if(uo[5] || uo[4]) $fatal(1,"PPS-to-fixed mode wrong");
        old_requests=requests; apply_code(37,0,1); apply_code(133,0,1);
        if(load_on || requests!=old_requests) $fatal(1,"fixed mode truncated upper DIP bits");
        apply_code(20,0,0); wait(load_on && actual_volts==20);
        apply_code(209,1,0); wait_pps(209);
        old_requests=requests; pps_mode=0; pps_target=20; #10000000;
        if(!load_on || model.actual_mv!=20900 || requests!=old_requests) $fatal(1,"MODE changed without APPLY");
        pps_mode=1; pps_target=209;
        stall=1; #30000000; apply_code(90,1,1); stall=0; #40000000;
        if(load_on) $fatal(1,"busy PPS request queued");
        apply_code(209,1,0); wait_pps(209);
        model.adc_offset=8; #30000000; if(load_on) $fatal(1,"bad PPS ADC accepted");
        model.adc_offset=0; wait_pps(209);
        model.avs_contract_current=19; #30000000; if(load_on) $fatal(1,"low PPS contract current accepted");
        model.avs_contract_current=20; wait_pps(209);
        model.pps_caps1=0; fail_closed; model.pps_caps1=8'h9e; recover;
        // Third APDO is selected when the first two cannot supply >=1 A.
        model.pps_caps0=8'h89; model.pps_caps1=0; recover;
        apply_code(160,1,0); wait_pps(160);
        if(model.contract_code!=8) $fatal(1,"third PPS APDO not selected");
        model.pps_caps0=8'h9e; model.pps_caps1=8'h9e; recover;
        model.pps_ranges=8'h7b; apply_code(60,1,0); fail_closed;
        model.pps_ranges=8'h79; recover;
        model.pps_ranges=8'h7a; apply_code(49,1,0); fail_closed;
        model.pps_ranges=8'h79; recover;
        // Rounded summary can advertise 11 V even when the real maximum is
        // 10.4 V. A rejected 10.5 V request must never enable the old 10.4 V rail.
        model.pps_max0_mv=10400; apply_code(104,1,0); wait_pps(104);
        apply_code(105,1,0); fail_closed; model.pps_max0_mv=11000; recover;
        model.pps_caps0=0; model.pps_caps1=0; model.pps_caps2=0;
        pps_mode=0; pps_target=5; ui[7:3]=5; rst_n=0; #10000; rst_n=1;
        wait(load_on && actual_volts==5); old_requests=requests; apply_code(50,1,1);
        if(load_on || requests!=old_requests) $fatal(1,"PPS absent but requested");
        model.pps_caps0=8'h9e; model.pps_caps1=8'h9e; model.pps_caps2=8'h9e; restart(50);
        ui[2]=1; #10; if(load_on) $fatal(1,"raw PD fault failed");
        #5000; ui[2]=0; #10000000; if(load_on) $fatal(1,"PD fault did not latch");
        recover; power_fault_n=0; #10; if(load_on) $fatal(1,"raw eFuse fault failed");
        #5000; power_fault_n=1; #10000000; if(load_on) $fatal(1,"eFuse fault did not latch");
        recover; acknowledge=0; fail_closed; acknowledge=1; restart(50);
        ena=0; #1000; if(uio_oe!=0 || uo!=0 || load_on) $fatal(1,"PPS deselect failed");
        $display("PASS PPS8: all 178 100mV targets, three APDOs, split encoding, fresh W1C completion, neighboring rejection, rounded range rejection, PPS/fixed transitions, GPIO/OFF/busy, ADC/current, faults and reset");
        $finish;
    end
    always @(negedge clk) begin
        #1;
        if(boot_check && load_on && model.actual_mv!=3300) $fatal(1,"PPS boot intermediate load pulse");
        if(load_on && (!ena || !rst_n || !power_fault_n || ui[2])) $fatal(1,"PPS load raw guard failed");
    end
    initial begin #20000000000; $fatal(1,"PPS8 watchdog"); end
endmodule
