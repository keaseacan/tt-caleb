`timescale 1ns/1ps
`default_nettype none
// Public pins only, exact synthesized 10 MHz defaults. Also used for gate tests.
module tb_husb_production;
    reg clk=0;
    always #50 clk=!clk;
    reg rst_n=0,ena=1;
    reg pps_mode=0;
    reg [7:0] pps_target=0;
    reg [7:0] ui=0<<3;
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
    tt_um_caleb_pd_sink dut(.ui_in(pps_mode ? pps_target : {3'b000,ui[7:3]}),.uo_out(uo),.uio_in(uio_in),
        .uio_out(uio_out),.uio_oe(uio_oe),.ena(ena),.clk(clk),.rst_n(rst_n));
    husb238a_model #(.CLK_HZ(10000000),.ATTACH_MS(150)) model(.clk(clk),
        .physical_attach(1'b1),.acknowledge(1'b1),.reject_next(1'b0),.stall(1'b0),
        .device_fault(1'b0),.thermal_fault(1'b0),.bad_adc(1'b0),.source_caps(5'b11011),
        .scl(scl),.sda(sda),.actual_volts(actual_volts),.request_count(requests),
        .device_attached(device_attached));
    task wait_load;
        input [7:0] voltage;
        integer watchdog;
        begin
            watchdog=0;
            while((load_on!==1'b1 || actual_volts!=voltage) && watchdog<4000000) begin
                @(negedge clk); watchdog=watchdog+1;
            end
            if(load_on!==1'b1 || actual_volts!=voltage || uo[0]!==1'b1) begin
                $display("debug pins: uo=%h out=%h oe=%h scl=%b sda=%b requests=%0d attached=%b control=%h cfg=%h/%h/%h select=%h",
                    uo,uio_out,uio_oe,scl,sda,requests,device_attached,
                    model.registers[2],model.registers[13],model.registers[14],
                    model.registers[15],model.registers[25]);
                $fatal(1,"production: no %0d V contract",voltage);
            end
            $display("production: %0d V ready at %0t",voltage,$time);
            if(!uo[0] || !uo[6] || uo[2:1]!=0 || uo[5] !== (model.contract_code==13))
                $fatal(1,"production: invalid status byte %h",uo);
        end
    endtask
    task apply_target;
        input integer voltage;
        input integer reject_expected;
        begin
            ui[7:3]=voltage; #1000000; ui[0]=1; #25000000;
            if(uio_out[7]!==1 || uo[1]!==reject_expected[0])
                $fatal(1,"production DIP handshake: target=%0d pins=%h",voltage,uio_out);
            ui[0]=0; #25000000;
            if(uio_out[7]!==0) $fatal(1,"production ACK did not clear");
        end
    endtask
    integer v,old_requests;
    reg boot_check=1;
    initial begin
        #2000; rst_n=1; #250000000;
        if(load_on || uo[6:4]!=0 || !uo[0] || uo[1])
            $fatal(1,"boot DIP=0 failed OFF/READY");
        ui[7:3]=20; #5000000;
        if(load_on) $fatal(1,"DIP-only change enabled load");
        apply_target(5,0); wait_load(5);
        apply_target(9,0); wait_load(9); apply_target(15,0); wait_load(15);
        apply_target(20,0); wait_load(20);
        old_requests=requests; apply_target(12,1);
        if(load_on || requests!=old_requests || uo[2]) $fatal(1,"unsupported DIP not rejected");
        apply_target(20,0); wait_load(20);
        power_fault_n=0; #1000;
        if(load_on!==1'b0) $fatal(1,"production: fault did not disable load");
        #10000; power_fault_n=1; #3000000;
        if(load_on!==1'b0) $fatal(1,"production: fault did not latch");
        ena=0; #1000;
        if(uio_oe!==0 || uo!==0 || load_on!==1'b0)
            $fatal(1,"production: deselection did not release outputs");
        $display("PASS HUSB238A production: 10 MHz defaults, 150 ms attach, DIP boot OFF, 5/9/15/20 V, APPLY/ACK/REJECT, faults and deselection");
        $finish;
    end
    always @(negedge clk) begin
        #1;
        if(load_on===1'b1 && (!rst_n || !ena || !power_fault_n || !device_attached))
            $fatal(1,"production: enabled load in disabled/faulted state");
        if(load_on===1'b1 && actual_volts==0) $fatal(1,"production: no physical voltage");
    end
    initial begin #1000000000; $fatal(1,"production watchdog"); end
    // Two-wire Pmod I2C on uio[2:3]; controls must never be driven.
    always @(negedge clk) begin
        #1;
        if((uio_oe & 8'b01100011)!==0) $fatal(1,"pinout: input pin driven");
        if(uio_out[3:2]!==0) $fatal(1,"pinout: I2C must only drive zero/release");
    end
endmodule
