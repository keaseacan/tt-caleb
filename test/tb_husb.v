`timescale 1ns/1ps
`default_nettype none
module tb_husb;
    reg clk=0;
    always #500 clk=!clk;
    reg rst_n=0,ena=1;
    reg [7:0] ui=0;
    wire [7:0] uo,uio_out,uio_oe;
    tri1 scl,sda;
    reg power_fault_n=1,physical_attach=1,acknowledge=1,reject_next=0;
    reg stall=0,device_fault=0,thermal_fault=0,bad_adc=0,stretch=0;
    reg [4:0] source_caps=5'b11011;
    assign scl=(uio_oe[0] && !uio_out[0]) || stretch ? 1'b0 : 1'bz;
    assign sda=uio_oe[1] && !uio_out[1] ? 1'b0 : 1'bz;
    wire [7:0] uio_in={4'b0000,power_fault_n,1'b1,sda,scl};
    wire load_on=uio_out[4] && uio_oe[4];
    wire [7:0] actual_volts;
    wire [15:0] requests;
    wire device_attached;
    wire [7:0] expected_volts=dut.host.goal==0 ? 8'd5 : dut.host.goal==1 ? 8'd9 :
        dut.host.goal==2 ? 8'd12 : dut.host.goal==3 ? 8'd15 : 8'd20;
    tt_um_caleb_pd_sink #(.CLK_HZ(1000000),.STARTUP_MS(2),.DEBOUNCE_MS(3),
        .POLL_MS(2),.TIMEOUT_MS(80)) dut(.ui_in(ui),.uo_out(uo),.uio_in(uio_in),
        .uio_out(uio_out),.uio_oe(uio_oe),.ena(ena),.clk(clk),.rst_n(rst_n));
    husb238a_model model(.clk(clk),.physical_attach(physical_attach),.acknowledge(acknowledge),
        .reject_next(reject_next),.stall(stall),.device_fault(device_fault),
        .thermal_fault(thermal_fault),.bad_adc(bad_adc),.source_caps(source_caps),
        .scl(scl),.sda(sda),.actual_volts(actual_volts),.request_count(requests),
        .device_attached(device_attached));
    task wait_load;
        input [7:0] voltage;
        integer watchdog;
        begin
            watchdog=0;
            while((load_on!==1'b1 || actual_volts!=voltage) && watchdog<120000) begin
                @(negedge clk); watchdog=watchdog+1;
            end
            if(load_on!==1'b1 || actual_volts!=voltage)
                $fatal(1,"no %0d V: state=%0d error=%b match=%b goal=%0d ADC=%0d requests=%0d",
                    voltage,dut.host.state,dut.host.error,dut.host.contract_match,
                    dut.host.goal,dut.host.measured_voltage,requests);
        end
    endtask
    task button;
        input integer index;
        begin ui[index]=1; #6000000; ui[index]=0; #6000000; end
    endtask
    task reset_chip;
        begin rst_n=0; #10000; rst_n=1; end
    endtask
    task detach_reattach;
        begin physical_attach=0; #10000000; physical_attach=1; wait_load(5); end
    endtask
    integer old_requests;
    initial begin
        #10000; rst_n=1; wait_load(5);
        if(dut.capabilities!=5'b11011) $fatal(1,"wrong HUSB238A capability mask");
        physical_attach=0; #10000000;
        if(load_on) $fatal(1,"detach was not detected by polling");
        physical_attach=1; wait_load(5);
        button(0); wait_load(9);
        old_requests=requests;
        ui[0]=1; #100000; ui[0]=0; #100000; ui[0]=1; #100000; ui[0]=0; #4000000;
        if(requests!=old_requests) $fatal(1,"button bounce caused a request");
        button(0); wait_load(15);
        button(0); wait_load(20);
        old_requests=requests; button(0);
        if(requests!=old_requests) $fatal(1,"maximum voltage wrapped");
        source_caps=5'b11111; #15000000;
        button(1); wait_load(15); button(1); wait_load(12);
        model.nine_current=5; #15000000;
        button(1); wait_load(5); // Skip the 0.5 A 9 V offer.
        button(0); wait_load(12);
        ui[1:0]=3; #6000000; ui[1:0]=0; #6000000;
        wait_load(12);
        // A slave stretches an existing low clock period; pulling an idle or
        // high SCL low would inject a new clock edge rather than stretch it.
        @(negedge scl); stretch=1; #100000; stretch=0; #6000000;
        if(dut.host.error) $fatal(1,"valid clock stretching caused an error");
        // Unsolicited AMS: disconnect temporarily, then revalidate the contract.
        stall=1; #12000000;
        if(load_on) $fatal(1,"load stayed enabled during an AMS");
        stall=0; wait_load(12);
        ui[2]=1; #1000;
        if(load_on) $fatal(1,"HUSB238A fault did not gate the load immediately");
        #10000; ui[2]=0; #4000000;
        if(load_on) $fatal(1,"HUSB238A fault did not latch");
        detach_reattach;
        power_fault_n=0; #1000;
        if(load_on) $fatal(1,"eFuse fault did not gate the load immediately");
        #10000; power_fault_n=1; #4000000;
        if(load_on) $fatal(1,"eFuse fault did not latch");
        detach_reattach;
        // A matching contract register alone is insufficient: check measured VBUS.
        bad_adc=1; reset_chip; #30000000;
        if(load_on) $fatal(1,"load enabled with out-of-window VBUS");
        bad_adc=0; wait_load(5);
        reject_next=1; button(0); reject_next=0; #100000000;
        if(load_on || !dut.host.error) $fatal(1,"rejected voltage did not fail closed");
        detach_reattach;
        device_fault=1; #12000000;
        if(load_on || !dut.host.error) $fatal(1,"status-register fault did not disable load");
        device_fault=0; detach_reattach;
        thermal_fault=1; #12000000;
        if(load_on || !dut.host.error) $fatal(1,"thermal fault did not disable load");
        thermal_fault=0; detach_reattach;
        model.contract_current=20; reset_chip; #100000000;
        if(load_on || !dut.host.error) $fatal(1,"contract below 1 A was accepted");
        model.contract_current=125; detach_reattach;
        model.nine_current=30; model.five_current=5; reset_chip; wait_load(9);
        model.five_current=30; reset_chip; wait_load(5);
        source_caps=0; reset_chip; #100000000;
        if(load_on || !dut.host.error) $fatal(1,"missing usable offers did not time out");
        source_caps=5'b11011; detach_reattach;
        ena=0; #1000;
        if(load_on || uio_oe!=0 || uo!=0) $fatal(1,"deselection did not release outputs");
        acknowledge=0; ena=1; #10000000;
        if(load_on || !dut.host.error) $fatal(1,"I2C NACK did not fail closed");
        rst_n=0; #10000; acknowledge=1; stretch=1; rst_n=1; #10000000;
        if(load_on || !dut.host.error) $fatal(1,"stuck SCL did not fail closed");
        $display("PASS HUSB238A: initialization/address, PDOs, buttons, ADC validation, AMS, faults, rejection, detach, NACK/stretch/stuck bus");
        $finish;
    end
    always @(negedge clk) begin
        #1;
        if(load_on && (!rst_n || !ena || !power_fault_n || ui[2] ||
            (device_attached && actual_volts!=expected_volts)))
            $fatal(1,"load enabled with an invalid physical contract");
    end
    initial begin #1500000000; $fatal(1,"HUSB238A test watchdog"); end
endmodule
