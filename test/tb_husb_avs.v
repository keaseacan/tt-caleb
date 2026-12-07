`timescale 1ns/1ps
`default_nettype none
module tb_husb_avs;
    reg clk=0;
    always #500 clk=!clk;
    reg rst_n=0,ena=1;
    reg [7:0] ui=24<<3;
    wire [7:0] uo,uio_out,uio_oe;
    tri1 scl,sda;
    reg power_fault_n=1,physical_attach=1,acknowledge=1,reject_next=0;
    reg stall=0,device_fault=0,thermal_fault=0,bad_adc=0;
    reg [4:0] source_caps=5'b11011;
    wire [7:0] uio_in={4'b0000,power_fault_n,1'b1,sda,scl};
    assign scl=uio_oe[0] && !uio_out[0] ? 1'b0 : 1'bz;
    assign sda=uio_oe[1] && !uio_out[1] ? 1'b0 : 1'bz;
    wire load_on=uio_out[4] && uio_oe[4];
    wire [7:0] actual_volts;
    wire [15:0] requests;
    wire device_attached;
    tt_um_caleb_pd_sink #(.CLK_HZ(1000000),.STARTUP_MS(2),.DEBOUNCE_MS(3),
        .POLL_MS(2),.TIMEOUT_MS(120)) dut(.ui_in(ui),.uo_out(uo),.uio_in(uio_in),
        .uio_out(uio_out),.uio_oe(uio_oe),.ena(ena),.clk(clk),.rst_n(rst_n));
    husb238a_model #(.EPR_SUPPORTED(1)) model(.clk(clk),.physical_attach(physical_attach),
        .acknowledge(acknowledge),.reject_next(reject_next),.stall(stall),
        .device_fault(device_fault),.thermal_fault(thermal_fault),.bad_adc(bad_adc),
        .source_caps(source_caps),.scl(scl),.sda(sda),.actual_volts(actual_volts),
        .request_count(requests),.device_attached(device_attached));
    task wait_load;
        input integer voltage;
        integer age;
        begin
            age=0;
            while((load_on!==1'b1 || actual_volts!=voltage) && age<180000) begin
                @(negedge clk); age=age+1;
            end
            if(load_on!==1'b1 || actual_volts!=voltage)
                $fatal(1,"AVS: no %0d V; state=%0d err=%b epr=%b range=%0d power=%b goal=%0d/%0d code=%0d",
                    voltage,dut.host.state,dut.host.error,model.epr_mode,dut.host.avs_range,
                    dut.host.avs_power,dut.host.goal,dut.host.avs_goal,model.contract_code);
        end
    endtask
    task apply_target;
        input integer voltage;
        input integer reject_expected;
        begin
            ui[7:3]=voltage; #1000000; ui[0]=1; #6000000;
            if(uio_out[7]!==1 || uio_out[6]!==reject_expected[0])
                $fatal(1,"AVS DIP handshake: target=%0d pins=%h",voltage,uio_out);
            ui[0]=0; #6000000;
            if(uio_out[7]!==0) $fatal(1,"AVS ACK did not clear");
        end
    endtask
    task recover;
        begin
            ui[7:3]=5; physical_attach=0; #12000000;
            if(load_on) $fatal(1,"AVS: detached load remained on");
            physical_attach=1; wait_load(5);
        end
    endtask
    task to_avs16;
        begin apply_target(16,0); wait_load(16); end
    endtask
    task expect_closed;
        begin
            #150000000;
            if(load_on || !dut.host.error) $fatal(1,"AVS: invalid transaction did not fail closed");
        end
    endtask
    integer v,old_requests,old_entries;
    reg boot_check=1;
    initial begin
        #10000; rst_n=1; wait_load(24);
        boot_check=0;
        if(model.entry_count!=1 || model.cap_count!=1 || model.contract_code!=13)
            $fatal(1,"AVS: automatic DIP capture missed EPR entry/caps");
        for(v=16;v<=28;v=v+1) begin apply_target(v,0); wait_load(v); end
        if(model.registers[8'h1e]!=8'h18 || model.registers[8'h20]!=8'h94)
            $fatal(1,"AVS: 28 V request encoding incorrect");
        old_requests=requests; apply_target(28,0);
        if(requests!=old_requests || actual_volts!=28 || !load_on)
            $fatal(1,"AVS: identical target renegotiated");
        apply_target(31,1);
        if(load_on || uo[6] || requests!=old_requests) $fatal(1,"AVS: invalid DIP accepted");
        apply_target(28,0); wait_load(28);
        apply_target(20,0); wait_load(20);
        if(model.epr_mode || model.contract_code!=5 || model.exit_count!=2)
            $fatal(1,"AVS: direct 20 V failed SPR-before-EPR-exit sequence");
        // EPR denied by a cable must not block explicitly requested fixed 20 V.
        model.allow_entry=0; old_entries=model.entry_count;
        apply_target(5,0); wait_load(5); apply_target(20,0); wait_load(20);
        if(model.entry_count!=old_entries) $fatal(1,"fixed 20 V attempted EPR");
        model.allow_entry=1;
        source_caps=5'b00011; #20000000;
        apply_target(15,0); wait_load(15);
        if(model.contract_code!=13) $fatal(1,"missing fixed 15 V did not use AVS");
        apply_target(20,0); wait_load(20);
        if(model.contract_code!=13) $fatal(1,"missing fixed 20 V did not use AVS");
        source_caps=5'b11011; #20000000;
        to_avs16;

        // The ADC must distinguish adjacent 1 V targets at both ends.
        model.adc_offset=-8; #20000000;
        if(load_on) $fatal(1,"AVS: adjacent lower measured voltage accepted");
        model.adc_offset=0; wait_load(16);
        model.adc_offset=8; #20000000;
        if(load_on) $fatal(1,"AVS: adjacent higher measured voltage accepted");
        model.adc_offset=0; wait_load(16);
        // Correct APDO current units are 50 mA, without the fixed-PDO offset.
        model.avs_contract_current=19; #20000000;
        if(load_on) $fatal(1,"AVS: 0.95 A contract accepted");
        model.avs_contract_current=20; wait_load(16);
        model.epr_mode=0; expect_closed; recover;

        // Entry can fail because the source or cable declines EPR.
        model.allow_entry=0; old_entries=model.entry_count;
        apply_target(24,0); expect_closed;
        if(model.entry_count!=old_entries+1) $fatal(1,"AVS: repeated denied EPR entry");
        model.allow_entry=1; recover;
        model.epr_avs_pdp=27; old_requests=requests;
        apply_target(24,0); expect_closed;
        if(requests!=old_requests) $fatal(1,"AVS: insufficient source PDP requested");
        model.epr_avs_pdp=140; recover;
        model.epr_avs_caps=8'ha3; apply_target(24,0); expect_closed;
        model.epr_avs_caps=8'h9e; recover; // Nonstandard rounded maximum is rejected.
        apply_target(24,0); expect_closed;
        model.epr_avs_caps=8'ha2; recover;
        to_avs16;
        model.epr_avs_pdp=0; expect_closed; model.epr_avs_pdp=140; recover;

        // 36/48 V AVS chargers are accepted, but the user limit remains 28 V.
        model.epr_avs_caps=8'hc2; model.epr_avs_pdp=36; to_avs16; recover;
        model.epr_avs_caps=8'hf2; model.epr_avs_pdp=48; to_avs16;
        reject_next=1; apply_target(17,0); expect_closed; reject_next=0; recover;
        to_avs16; ui[2]=1; #10;
        if(load_on) $fatal(1,"AVS: raw HUSB FAULT did not gate load");
        #5000; ui[2]=0; #20000000;
        if(load_on) $fatal(1,"AVS: HUSB FAULT did not latch");
        recover; to_avs16; acknowledge=0; expect_closed;
        acknowledge=1; ui[7:3]=5; rst_n=0; #10000; rst_n=1; wait_load(5);
        to_avs16; ena=0; #2000;
        if(uio_oe!==0 || uo!==0 || load_on) $fatal(1,"AVS: deselection failed");
        $display("PASS EPR AVS: DIP auto-start24, 16..28 V sweep, exact fixed20 preference, entry/capabilities/exit, encoding, ADC/current/PDP/range checks, rejection, EPR loss, faults, detach, NACK and reset");
        $finish;
    end
    always @(negedge clk) begin
        #1;
        if(boot_check && load_on && actual_volts!=24) $fatal(1,"boot enabled an intermediate voltage");
        if(load_on && (!ena || !rst_n || !power_fault_n || ui[2]))
            $fatal(1,"AVS: load enabled during reset/deselect/raw fault");
        // Physical detach is sampled by polling; raw protection inputs gate
        // immediately. Do not mistake the documented polling delay for a fault.
        if(load_on && physical_attach && device_attached && (actual_volts<5 || actual_volts>28))
            $fatal(1,"AVS: load enabled outside board voltage range");
    end
    initial begin #8000000000; $fatal(1,"AVS test watchdog"); end
endmodule
