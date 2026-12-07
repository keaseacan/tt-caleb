`timescale 1ns/1ps
`default_nettype none
module tb_system;
    reg clk=0;
    always #500 clk=!clk; // 1 MHz; tick_ms retains its real 1 ms meaning.
    reg rst_n=0,ena=1;
    reg [7:0] ui=0;
    wire [7:0] uo,uio_out,uio_oe;
    tri1 scl,sda;
    reg power_fault_n=1,physical_attach=1,cc2=0,acknowledge=1;
    reg reject_next=0,fail_next=0,stretch=0;
    assign scl=(uio_oe[0] && !uio_out[0]) || stretch ? 1'b0 : 1'bz;
    assign sda=uio_oe[1] && !uio_out[1] ? 1'b0 : 1'bz;
    wire [7:0] uio_in={4'b0000,power_fault_n,1'b1,sda,scl};
    wire load_on=uio_out[4] && uio_oe[4];
    wire [7:0] requested_volts;
    wire [15:0] request_count,sink_caps_count,reject_count,hard_reset_count;
    tt_um_caleb_pd_sink #(.CLK_HZ(1000000),.I2C_HZ(100000),.ATTACH_MS(2),
        .DEBOUNCE_MS(3),.CAPS_TIMEOUT_MS(80),.RESET_WAIT_MS(10)) dut (
        .ui_in(ui),.uo_out(uo),.uio_in(uio_in),.uio_out(uio_out),.uio_oe(uio_oe),
        .ena(ena),.clk(clk),.rst_n(rst_n));
    fusb302_model model(.clk(clk),.physical_attach(physical_attach),.cc2_orientation(cc2),
        .acknowledge(acknowledge),.reject_next(reject_next),.fail_next(fail_next),
        .scl(scl),.sda(sda),.requested_volts(requested_volts),
        .request_count(request_count),.sink_caps_count(sink_caps_count),
        .reject_count(reject_count),.hard_reset_count(hard_reset_count));
    task wait_load;
        input [7:0] voltage;
        integer watchdog;
        begin
            watchdog=0;
            while((!load_on || requested_volts!=voltage) && watchdog<120000) begin
                @(negedge clk); watchdog=watchdog+1;
            end
            if(!load_on || requested_volts!=voltage) begin
                $display("debug host=%0d policy=%0d hostfault=%0d tx=%0d fifo=%0d/%0d",
                    dut.host.state,dut.policy.state,dut.host_fault,request_count,model.head,model.tail);
                $fatal(1,"no %0d V contract",voltage);
            end
        end
    endtask
    task button;
        input integer index;
        begin ui[index]=1; #6000000; ui[index]=0; #6000000; end
    endtask
    integer old_count;
    initial begin
        #10000; rst_n=1;
        wait_load(5);
        if(dut.capabilities!=5'b11011) $fatal(1,"wrong PDO capability mask");
        button(0); wait_load(9);
        old_count=request_count;
        // Bouncing shorter than the 3 ms debounce must not cause a request.
        ui[0]=1; #100000; ui[0]=0; #100000; ui[0]=1; #100000; ui[0]=0; #4000000;
        if(request_count!=old_count) $fatal(1,"button bounce generated a request");
        button(0); wait_load(15); // 12 V was not advertised.
        button(0); wait_load(20);
        old_count=request_count; button(0);
        if(request_count!=old_count) $fatal(1,"maximum voltage wrapped");
        reject_next=1; button(1); wait_load(20); reject_next=0;
        model.control_message(8); #12000000;
        if(sink_caps_count!=1) $fatal(1,"Get_Sink_Cap was not answered");
        model.control_message(10); #12000000;
        if(reject_count!=1) $fatal(1,"PR_Swap must be rejected");
        model.expected_sink_id=0; model.source_id=0; model.control_message(13);
        #12000000; model.source_capabilities; wait_load(20);
        // Duplicate source request: drain it but answer only once.
        old_count=sink_caps_count;
        model.control_message(8); model.source_id=model.source_id-3'd1;
        model.control_message(8); #20000000;
        if(sink_caps_count!=old_count+1) $fatal(1,"duplicate MessageID was not filtered");
        power_fault_n=0; #1000;
        if(load_on) $fatal(1,"external fault did not immediately disable load");
        #10000; power_fault_n=1; #2000000;
        if(load_on) $fatal(1,"fault did not latch");
        physical_attach=0; #10000000;
        if(load_on) $fatal(1,"detach did not disable the output");
        cc2=1; physical_attach=1;
        wait_load(5);
        if(!dut.cc2) $fatal(1,"CC2 orientation was not detected");
        model.nine_current=50; model.source_capabilities; #15000000; wait_load(5);
        if(dut.capabilities[1]) $fatal(1,"a PDO below the requested current must be excluded");
        button(0); wait_load(15);
        button(1); wait_load(5);
        model.nine_current=300; model.source_capabilities; #15000000; wait_load(5);
        model.include_twelve=1; model.source_capabilities; #15000000; wait_load(5);
        button(0); wait_load(9);
        button(0); wait_load(12); // Newly advertised 12 V is PDO #6, not voltage index #2.
        button(1); wait_load(9);
        fail_next=1; button(0); fail_next=0;
        #30000000; wait_load(9); // Recovery re-requests the last confirmed voltage.
        if(hard_reset_count==0) $fatal(1,"TX retry failure did not initiate Hard Reset");
        // An actual clock-stretch interval below the 1 ms byte-engine timeout.
        stretch=1; #100000; stretch=0; #5000000;
        if(dut.host_fault) $fatal(1,"valid clock stretching caused a bus fault");
        ena=0; #1000;
        if(load_on || uio_oe!=0 || uo!=0) $fatal(1,"deselection did not release outputs");
        #10000; acknowledge=0; ena=1; #10000000;
        if(!dut.host_fault || load_on) $fatal(1,"I2C NACK must latch an error with output off");
        rst_n=0; #10000; acknowledge=1; stretch=1; rst_n=1; #5000000;
        if(!dut.host_fault || load_on) $fatal(1,"stuck SCL must time out with output off");
        $display("PASS system: pin-level I2C, CC1/CC2, PDO parsing, buttons, requests, replies, duplicate filtering, faults, resets, stretch/NACK/stuck-bus");
        $finish;
    end
    always @(posedge clk) if(load_on && (!dut.contract_valid || !rst_n || !ena || !power_fault_n))
        $fatal(1,"LOAD_EN without a valid enabled contract");
    initial begin #1000000000; $fatal(1,"system watchdog"); end
endmodule
