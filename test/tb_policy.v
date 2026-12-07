`timescale 1ns/1ps
`default_nettype none
module tb_policy;
    reg clk=0;
    always #5 clk=!clk;
    reg rst=1,tick_ms=0,attached=0,up_press=0,down_press=0;
    reg [4:0] caps=0,rx_type=0;
    reg [14:0] positions=15'b101_100_011_010_001;
    reg [2:0] rx_count=0;
    reg rx_valid=0,tx_ready=0,tx_done=0,tx_error=0,reset_event=0;
    wire tx_valid,tx_has_data,tx_reset_ids,contract_valid,error,busy;
    wire [4:0] tx_type;
    wire [31:0] tx_object;
    wire [2:0] selected;
    wire [3:0] state;
    pd_fixed_policy #(.CAPS_TIMEOUT_MS(8),.RESPONSE_TIMEOUT_MS(8),
        .TRANSITION_TIMEOUT_MS(8),.RESET_WAIT_MS(4)) dut (
        .clk(clk),.rst(rst),.tick_ms(tick_ms),.attached(attached),
        .up_press(up_press),.down_press(down_press),.capabilities(caps),.positions(positions),
        .rx_valid(rx_valid),.rx_type(rx_type),.rx_count(rx_count),
        .tx_ready(tx_ready),.tx_done(tx_done),.tx_error(tx_error),.reset_event(reset_event),
        .tx_valid(tx_valid),.tx_type(tx_type),.tx_has_data(tx_has_data),
        .tx_reset_ids(tx_reset_ids),.tx_object(tx_object),
        .contract_valid(contract_valid),.error(error),.selected(selected),.busy(busy),.state(state));
    task cycles;
        input integer n;
        repeat(n) @(negedge clk);
    endtask
    task check;
        input condition;
        input [511:0] message;
        if(condition!==1'b1) begin $display("FAIL: %0s (state=%0d)",message,state); $fatal; end
    endtask
    task receive;
        input [4:0] kind;
        input [2:0] objects;
        begin
            @(negedge clk); rx_type=kind; rx_count=objects; rx_valid=1;
            @(negedge clk); rx_valid=0;
        end
    endtask
    task send_ack;
        input [4:0] kind;
        input data_expected;
        integer watchdog;
        begin
            watchdog=0;
            while(!tx_valid && watchdog<20) begin cycles(1); watchdog=watchdog+1; end
            check(tx_valid,"transmit command missing");
            check(tx_type==kind,"wrong transmitted message type");
            check(tx_has_data==data_expected,"wrong number of transmitted data objects");
            tx_ready=1; cycles(1); tx_ready=0;
            cycles(2); tx_done=1; cycles(1); tx_done=0; cycles(1);
        end
    endtask
    task negotiate;
        input [2:0] expected;
        begin
            send_ack(2,1);
            receive(6,0); check(!contract_valid,"unsolicited PS_RDY before Accept must be ignored");
            receive(3,0); check(!contract_valid,"load enabled after Accept, before PS_RDY");
            receive(6,0); cycles(1);
            check(contract_valid && selected==expected,"wrong confirmed voltage");
        end
    endtask
    task tick;
        begin tick_ms=1; cycles(1); tick_ms=0; cycles(1); end
    endtask
    initial begin
        cycles(3); rst=0; cycles(2); attached=1; cycles(2);
        caps=5'b11011; // 5,9,15,20 V; deliberately no 12 V.
        receive(1,5); cycles(2);
        check(tx_object[30:28]==1,"5 V must use the advertised PDO position");
        check(tx_object[19:10]==100 && tx_object[9:0]==100,"RDO must request 1 A");
        check(tx_object[27:24]==1,"unexpected RDO policy bits");
        negotiate(0);
        up_press=1; cycles(1); up_press=0; cycles(2);
        check(!contract_valid,"load must be disabled during renegotiation"); negotiate(1);
        up_press=1; cycles(1); up_press=0; cycles(2); negotiate(3);
        up_press=1; cycles(1); up_press=0; cycles(2); negotiate(4);
        up_press=1; cycles(1); up_press=0; cycles(3);
        check(contract_valid && !tx_valid,"UP at maximum must not wrap");
        down_press=1; cycles(1); down_press=0; cycles(2);
        send_ack(2,1); receive(4,0); cycles(1);
        check(contract_valid && selected==4,"Reject must retain the old contract");
        receive(8,0); send_ack(4,1);
        check(contract_valid,"Get_Sink_Cap must not drop the existing contract");
        receive(10,0); send_ack(4,0);
        check(contract_valid,"PR_Swap must be rejected without changing power role");
        receive(13,0); cycles(1);
        check(!contract_valid && tx_reset_ids,"Soft_Reset must reset IDs and disable load");
        send_ack(3,0); receive(1,5); cycles(2); negotiate(4);
        up_press=1; down_press=1; cycles(1); up_press=0; down_press=0; cycles(2);
        check(!tx_valid,"simultaneous buttons must be ignored");
        reset_event=1; cycles(1); reset_event=0;
        check(!contract_valid,"received Hard Reset must disable load");
        repeat(6) tick;
        caps=0; receive(1,1); cycles(2);
        check(error && !contract_valid,"no usable PDO must fail with load off");
        attached=0; cycles(1); attached=1; cycles(2);
        repeat(3) begin
            repeat(10) tick;
            if(tx_valid) begin send_ack(31,0); repeat(6) tick; end
        end
        repeat(10) tick;
        check(error && !contract_valid,"hard-reset recovery must be bounded");
        $display("PASS policy: selection, PDO mapping, RDO current, Accept/PS_RDY, Reject, replies, resets, timeout bounds");
        $finish;
    end
    initial begin #1000000; $fatal(1,"policy watchdog"); end
endmodule
