`timescale 1ns/1ps
`default_nettype none
// Uses the exact production parameters and only public chip pins. The same
// bench can run against RTL or a mapped/routed netlist with GF180 cell models.
module tb_production;
    reg clk=0;
    always #50 clk=!clk;
    reg rst_n=0,ena=1;
    reg [7:0] ui=0;
    wire [7:0] uo,uio_out,uio_oe;
    tri1 scl,sda;
    reg power_fault_n=1,physical_attach=1,cc2=0;
    wire [7:0] uio_in={4'b0000,power_fault_n,1'b1,sda,scl};
    assign scl=uio_oe[0] && !uio_out[0] ? 1'b0 : 1'bz;
    assign sda=uio_oe[1] && !uio_out[1] ? 1'b0 : 1'bz;
    wire load_on=uio_out[4] && uio_oe[4];
    wire [7:0] requested_volts;
    wire [15:0] requests,sink_caps,rejects,hard_resets;
    tt_um_caleb_pd_sink dut(.ui_in(ui),.uo_out(uo),.uio_in(uio_in),
        .uio_out(uio_out),.uio_oe(uio_oe),.ena(ena),.clk(clk),.rst_n(rst_n));
    fusb302_model #(.CLK_HZ(10000000)) model(.clk(clk),
        .physical_attach(physical_attach),.cc2_orientation(cc2),
        .acknowledge(1'b1),.reject_next(1'b0),.fail_next(1'b0),
        .scl(scl),.sda(sda),.requested_volts(requested_volts),
        .request_count(requests),.sink_caps_count(sink_caps),
        .reject_count(rejects),.hard_reset_count(hard_resets));
    task wait_load;
        input [7:0] voltage;
        integer watchdog;
        begin
            watchdog=0;
            while((load_on!==1'b1 || requested_volts!=voltage) && watchdog<3000000) begin
                @(negedge clk); watchdog=watchdog+1;
            end
            if(load_on!==1'b1 || requested_volts!=voltage)
                $fatal(1,"production: no %0d V contract",voltage);
            if(uio_out[5]!==1'b1) $fatal(1,"production: READY missing");
            $display("production: %0d V ready at %0t",voltage,$time);
        end
    endtask
    task button;
        input integer index;
        begin ui[index]=1; #25000000; ui[index]=0; #25000000; end
    endtask
    initial begin
        #2000; rst_n=1;
        wait_load(5);
        button(0); wait_load(9);
        button(0); wait_load(15);
        model.include_twelve=1; model.source_capabilities;
        #20000000; wait_load(15);
        button(1); wait_load(12);
        power_fault_n=0; #1000;
        if(load_on!==1'b0) $fatal(1,"production: fault did not gate the load");
        #10000; power_fault_n=1; #3000000;
        if(load_on!==1'b0) $fatal(1,"production: fault did not latch");
        physical_attach=0; #10000000;
        cc2=1; physical_attach=1; wait_load(5);
        ena=0; #1000;
        if(uio_oe!==8'b0 || uo!==8'b0 || load_on!==1'b0)
            $fatal(1,"production: deselection did not release outputs");
        $display("PASS production: exact 10 MHz defaults, attach, buttons, new PDO, fault latch, CC2, deselection");
        $finish;
    end
    always @(negedge clk) begin
        #1; // Let combinational fault gating settle after stimulus on this edge.
        if((!rst_n || !ena || !power_fault_n) && load_on===1'b1)
            $fatal(1,"production: enabled load while reset/deselected/faulted");
    end
    initial begin #1000000000; $fatal(1,"production watchdog"); end
endmodule
