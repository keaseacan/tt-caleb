`timescale 1ns/1ps
`default_nettype none
// Exact production defaults and public DUT pins; reused against routed gates.
module tb_husb_avs_production;
    reg clk=0;
    always #50 clk=!clk;
    reg rst_n=0,ena=1;
    reg [7:0] ui=24<<3;
    wire [7:0] uo,uio_out,uio_oe;
    tri1 scl,sda;
    reg power_fault_n=1;
    wire [7:0] uio_in={4'b0000,power_fault_n,1'b1,sda,scl};
    assign scl=uio_oe[0] && !uio_out[0] ? 1'b0 : 1'bz;
    assign sda=uio_oe[1] && !uio_out[1] ? 1'b0 : 1'bz;
    wire load_on=uio_out[4] && uio_oe[4];
    wire [7:0] actual_volts;
    wire [15:0] requests;
    wire device_attached;
    tt_um_caleb_pd_sink dut(.ui_in(ui),.uo_out(uo),.uio_in(uio_in),
        .uio_out(uio_out),.uio_oe(uio_oe),.ena(ena),.clk(clk),.rst_n(rst_n));
    husb238a_model #(.CLK_HZ(10000000),.ATTACH_MS(150),.EPR_SUPPORTED(1)) model(.clk(clk),
        .physical_attach(1'b1),.acknowledge(1'b1),.reject_next(1'b0),.stall(1'b0),
        .device_fault(1'b0),.thermal_fault(1'b0),.bad_adc(1'b0),.source_caps(5'b11011),
        .scl(scl),.sda(sda),.actual_volts(actual_volts),.request_count(requests),
        .device_attached(device_attached));
    task wait_load;
        input integer voltage;
        integer age;
        begin
            age=0;
            while((load_on!==1'b1 || actual_volts!=voltage) && age<4000000) begin
                @(negedge clk); age=age+1;
            end
            if(load_on!==1'b1 || actual_volts!=voltage || uio_out[5]!==1'b1)
                $fatal(1,"AVS production: no %0d V, actual=%0d requests=%0d code=%0d EPR=%b",
                    voltage,actual_volts,requests,model.contract_code,model.epr_mode);
            if(uo[4:0]!==voltage[4:0] || uo[7:6]!==0 || uo[5] !== (model.contract_code==13))
                $fatal(1,"AVS production: invalid public voltage/status readout %h",uo);
            $display("AVS production: %0d V ready at %0t",voltage,$time);
        end
    endtask
    task apply_target;
        input integer voltage;
        input integer reject_expected;
        begin
            ui[7:3]=voltage; #1000000; ui[0]=1; #25000000;
            if(uio_out[7]!==1 || uio_out[6]!==reject_expected[0])
                $fatal(1,"production DIP handshake: target=%0d pins=%h",voltage,uio_out);
            ui[0]=0; #25000000;
            if(uio_out[7]!==0) $fatal(1,"production ACK did not clear");
        end
    endtask
    integer v,old_requests;
    reg boot_check=1;
    initial begin
        #2000; rst_n=1; wait_load(24); boot_check=0;
        for(v=16;v<=28;v=v+1) begin apply_target(v,0); wait_load(v); end
        old_requests=requests; apply_target(28,0);
        if(requests!=old_requests || !load_on) $fatal(1,"same target renegotiated");
        apply_target(31,1);
        if(load_on || uo[6] || requests!=old_requests) $fatal(1,"invalid DIP accepted");
        apply_target(28,0); wait_load(28);
        apply_target(0,0);
        if(load_on || !uio_out[5] || uo[5:0]!=0) $fatal(1,"OFF/READY wrong");
        apply_target(27,0); wait_load(27);
        power_fault_n=0; #10;
        if(load_on!==1'b0) $fatal(1,"AVS production: raw eFuse fault did not gate load");
        #10000; power_fault_n=1; #3000000;
        if(load_on!==1'b0) $fatal(1,"AVS production: fault failed to latch");
        if(uo[6]!==1 || uo[4:0]!==0 || uo[5]!==0 || uo[7]!==0)
            $fatal(1,"AVS production: fault status/readout incorrect");
        // Reset while still in EPR must exit mode and establish a fresh 5 V contract.
        ui[7:3]=5; rst_n=0; #2000; rst_n=1; wait_load(5);
        if(model.epr_mode || model.exit_count!=2)
            $fatal(1,"AVS production: reset failed to exit EPR");
        ena=0; #1000;
        if(uio_oe!==0 || uo!==0 || load_on!==1'b0)
            $fatal(1,"AVS production: deselection failed");
        $display("PASS EPR AVS production: exact 10 MHz defaults, 150 ms attach, 16..28 V sweep, DIP/APPLY/ACK/REJECT/OFF, parallel readout, fault, reset/EPR exit and deselection");
        $finish;
    end
    always @(negedge clk) begin
        #1;
        if(boot_check && load_on===1'b1 && actual_volts!=24) $fatal(1,"production boot voltage blip");
        if(load_on===1'b1 && (!rst_n || !ena || !power_fault_n))
            $fatal(1,"AVS production: load enabled during reset/deselect/fault");
    end
    initial begin #2500000000; $fatal(1,"AVS production watchdog"); end
endmodule
