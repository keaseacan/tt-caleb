`timescale 1ns/1ps
`default_nettype none
module tb_husb_avs24;
    reg clk=0;
    always #500 clk=!clk;
    reg rst_n=0,ena=1;
    reg pps_mode=0;
    reg [7:0] pps_target=240;
    reg [7:0] ui=24<<3;
    wire [7:0] uo,uio_out,uio_oe;
    tri1 scl,sda;
    reg power_fault_n=1,physical_attach=1,acknowledge=1,reject_next=0;
    reg stall=0,device_fault=0,thermal_fault=0,bad_adc=0;
    reg [4:0] source_caps=5'b11011;
    wire [7:0] uio_in={1'b0,pps_mode,ui[2],1'b0,sda,scl,power_fault_n,ui[0]};
    assign scl=uio_oe[2] && !uio_out[2] ? 1'b0 : 1'bz;
    assign sda=uio_oe[3] && !uio_out[3] ? 1'b0 : 1'bz;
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
    task wait_avs;
        input integer voltage;
        integer age;
        begin
            age=0;
            while((load_on!==1 || model.actual_mv!=voltage*100) && age<400000) begin @(negedge clk); age=age+1; end
            #1;
            if(!load_on || model.actual_mv!=voltage*100 || uo[5:0]!==6'b100001 || model.contract_code!=13)
                $fatal(1,"AVS24 no code %0d: mv=%0d status=%h state=%0d epr=%b goal=%0d phase=%0d",voltage,model.actual_mv,uo,dut.host.state,model.epr_mode,dut.host.avs_goal,dut.host.epr_phase);
        end
    endtask
    task wait_fixed;
        input integer voltage;
        integer age;
        begin
            age=0;
            while((load_on!==1 || model.actual_mv!=voltage*1000) && age<400000) begin @(negedge clk); age=age+1; end
            #1;
            if(!load_on || model.actual_mv!=voltage*1000 || uo[5:0]!==6'b000001 || model.epr_mode)
                $fatal(1,"combined no fixed %0d V status=%h",voltage,uo);
        end
    endtask
    integer v,c,old_requests,entries;
    reg boot_check=1;
    initial begin
        model.fixed_completion=0;
        #10000; rst_n=1; wait_avs(240); boot_check=0;
        if(model.entry_count!=1 || model.cap_count!=1 || model.registers[8'h1e]!=240 || model.registers[8'h20]!=20)
            $fatal(1,"AVS24 boot entry/caps/encoding wrong");
        source_caps=5'b00011; #30000000;
        for(v=150;v<=240;v=v+1) begin apply_code(v,0,0); wait_avs(v);
            if(model.registers[8'h1e]!=v || model.registers[8'h20]!=20) $fatal(1,"AVS 100mV encoding code=%0d",v); end
        old_requests=requests; apply_code(240,0,0);
        if(!load_on || requests!=old_requests) $fatal(1,"same AVS target renegotiated");
        for(c=1;c<=255;c=c+1) begin
            if(c!=5 && c!=9 && c!=12 && c!=15 && c!=20 && (c<150 || c>240)) begin
                apply_code(c,0,1);
                if(load_on || requests!=old_requests || uo[2]) $fatal(1,"reserved AVS code %0d was not rejected locally",c);
            end
        end
        apply_code(15,0,1); apply_code(20,0,1); // Missing fixed offers never alias AVS.
        if(load_on || requests!=old_requests || uo[2]) $fatal(1,"AVS exceeded 24 V cap");
        apply_code(0,0,0); if(load_on || !uo[0]) $fatal(1,"AVS OFF/READY wrong");
        apply_code(240,0,0); wait_avs(240);
        source_caps=5'b11011; #30000000;
        apply_code(20,0,0); wait_fixed(20);
        if(model.exit_count!=1) $fatal(1,"fixed20 did not exit EPR");
        model.allow_entry=0; entries=model.entry_count;
        apply_code(5,0,0); wait_fixed(5); apply_code(20,0,0); wait_fixed(20);
        if(model.entry_count!=entries) $fatal(1,"fixed20 attempted EPR on SPR-only cable");
        model.allow_entry=1;
        model.five_current=5; recover;
        apply_code(240,0,0); wait_avs(240);
        apply_code(82,1,0); wait_pps(82);
        model.five_current=30; recover;
        apply_code(209,1,0); wait_pps(209);
        apply_code(240,0,0); wait_avs(240);
        if(model.entry_count!=3) $fatal(1,"PPS-to-AVS reentry wrong");
        apply_code(82,1,0); wait_pps(82);
        if(model.epr_mode || model.exit_count!=3) $fatal(1,"AVS-to-PPS exit wrong");
        apply_code(160,0,0); wait_avs(160);
        // The old rail lies within the new target's coarse ADC window.
        // A stale success flag must not re-enable a rejected 100 mV step.
        model.registers[9]=model.registers[9] | 8'h01;
        model.report_go_failure=0; reject_next=1; apply_code(161,0,0); fail_closed;
        if(model.actual_mv!=16000) $fatal(1,"rejected neighboring AVS target changed VBUS");
        reject_next=0; model.report_go_failure=1; recover; apply_code(161,0,0); wait_avs(161);
        reject_next=1; apply_code(160,0,0); fail_closed;
        if(model.actual_mv!=16100) $fatal(1,"rejected lower AVS neighbor changed VBUS");
        reject_next=0; recover; apply_code(160,0,0); wait_avs(160);
        model.adc_offset=-8; #30000000; if(load_on) $fatal(1,"low AVS ADC accepted");
        model.adc_offset=0; wait_avs(160);
        model.adc_offset=8; #30000000; if(load_on) $fatal(1,"high AVS ADC accepted");
        model.adc_offset=0; wait_avs(160);
        model.avs_contract_current=19; #30000000; if(load_on) $fatal(1,"low AVS current accepted");
        model.avs_contract_current=20; wait_avs(160);
        reject_next=1; apply_code(170,0,0); fail_closed; reject_next=0; recover;
        model.allow_entry=0; apply_code(240,0,0); fail_closed;
        model.allow_entry=1; recover;
        model.epr_avs_pdp=27; old_requests=requests; apply_code(240,0,0); fail_closed;
        if(requests!=old_requests+1) $fatal(1,"bad AVS PDP was requested"); // Only fixed5 staging is allowed.
        model.epr_avs_pdp=140; recover;
        model.epr_avs_caps=8'ha3; apply_code(240,0,0); fail_closed;
        model.epr_avs_caps=8'h9e; recover; apply_code(240,0,0); fail_closed;
        model.epr_avs_caps=8'ha2; recover;
        apply_code(240,0,0); wait_avs(240); model.epr_avs_pdp=0; fail_closed;
        model.epr_avs_pdp=140; recover;
        model.epr_avs_caps=8'hc2; model.epr_avs_pdp=36; apply_code(240,0,0); wait_avs(240); recover;
        model.epr_avs_caps=8'hf2; model.epr_avs_pdp=48; apply_code(240,0,0); wait_avs(240);
        model.epr_mode=0; fail_closed; recover;
        apply_code(240,0,0); wait_avs(240); ui[2]=1; #10; if(load_on) $fatal(1,"AVS raw fault failed");
        #5000; ui[2]=0; #10000000; if(load_on) $fatal(1,"AVS fault did not latch");
        recover; apply_code(240,0,0); wait_avs(240);
        acknowledge=0; fail_closed; acknowledge=1; restart(50);
        apply_code(240,0,0); wait_avs(240); ena=0; #1000;
        if(uio_oe!=0 || uo!=0 || load_on) $fatal(1,"combined deselect failed");
        $display("PASS combined AVS24: auto24, all 91 100mV AVS targets, cap, fixed preference, PPS/AVS/fixed transitions, strict EPR entry/exit, ADC/current/PDP/ranges, neighboring rejection/stale completion, EPR loss, faults, NACK/reset");
        $finish;
    end
    always @(negedge clk) begin
        #1;
        if(boot_check && load_on && model.actual_mv!=24000) $fatal(1,"AVS boot intermediate load pulse");
        if(load_on && (!ena || !rst_n || !power_fault_n || ui[2])) $fatal(1,"combined raw guard failed");
        if(load_on && model.actual_mv>24000) $fatal(1,"combined exceeded 24 V");
    end
    initial begin #20000000000; $fatal(1,"AVS24 unit watchdog"); end
endmodule
