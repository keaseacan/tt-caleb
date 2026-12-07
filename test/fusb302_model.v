`timescale 1ns/1ps
`default_nettype none
// Independent behavioural I2C slave + fixed-PDO charger. This is a simulation
// model, not an analog model or a USB-IF compliance test.
module fusb302_model #(
    parameter integer CLK_HZ=1000000
)(
    input wire clk, physical_attach, cc2_orientation,
    input wire acknowledge, reject_next, fail_next,
    inout wire scl, sda,
    output reg [7:0] requested_volts,
    output reg [15:0] request_count, sink_caps_count, reject_count, hard_reset_count
);
    localparam IDLE=0, ADDRESS=1, REGISTER=2, WRITE=3, READ=4, SLAVE_ACK=5,
        MASTER_ACK=6, WAIT_STOP=7;
    integer phase=IDLE, after_ack=IDLE, bit_count=0, ack_phase=0;
    reg slave_low=0, ack_ok=0, read_load=0;
    reg [7:0] shift=0, tx_byte=0, pointer=0;
    reg [7:0] registers[0:255];
    reg [7:0] fifo[0:127], frame[0:63];
    integer head=0, tail=0, frame_length=0;
    integer delay_caps=0, i, ordinal;
    reg source_contract=0, consumed_reject=0, consumed_fail=0;
    reg [2:0] source_id=0, expected_sink_id=0;
    reg [7:0] interrupt_a=0;
    reg [7:0] pdo_volts[0:7];
    reg [9:0] nine_current=300;
    reg include_twelve=0;
    assign sda=slave_low ? 1'b0 : 1'bz;

    task put;
        input [7:0] value;
        begin
            if(tail-head>=80) $fatal(1,"model RX FIFO overflow (real device is 80 bytes)");
            fifo[tail%128]=value; tail=tail+1;
        end
    endtask
    task packet_header;
        input [15:0] header;
        begin put(8'he0); put(header[7:0]); put(header[15:8]); end
    endtask
    task packet_crc;
        // CRC is already validated by the PHY in this model. Four FIFO bytes remain.
        begin put(0); put(0); put(0); put(0); end
    endtask
    task object_bytes;
        input [31:0] value;
        begin put(value[7:0]); put(value[15:8]); put(value[23:16]); put(value[31:24]); end
    endtask
    task control_message;
        input [4:0] kind;
        begin
            packet_header(16'h0160 | ({13'd0,source_id}<<9) | {11'd0,kind});
            packet_crc; source_id=source_id+3'd1;
        end
    endtask
    task source_capabilities;
        // Deliberately reordered, with an APDO between fixed PDOs and no 12 V.
        // The policy must use the advertised position, not its voltage index.
        begin
            packet_header((include_twelve ? 16'h6161 : 16'h5161) | ({13'd0,source_id}<<9));
            source_id=source_id+3'd1;
            object_bytes((32'd100<<10)|32'd300); pdo_volts[1]=5;
            object_bytes(32'hc0dc213c); pdo_volts[2]=0;
            object_bytes((32'd300<<10)|32'd300); pdo_volts[3]=15;
            object_bytes((32'd180<<10)|{22'd0,nine_current}); pdo_volts[4]=9;
            object_bytes((32'd400<<10)|32'd300); pdo_volts[5]=20;
            if(include_twelve) begin
                object_bytes((32'd240<<10)|32'd300); pdo_volts[6]=12;
            end
            packet_crc;
        end
    endtask
    task process_frame;
        reg [15:0] header;
        reg [31:0] object_value;
        reg [4:0] kind;
        reg [2:0] objects;
        integer suffix;
        begin
            header={frame[6],frame[5]}; kind=header[4:0]; objects=header[14:12];
            suffix=7+objects*4;
            if(frame_length!=suffix+4 || frame[0]!=8'h12 || frame[1]!=8'h12 ||
                frame[2]!=8'h12 || frame[3]!=8'h13 || frame[4]!=(8'h82+objects*4) ||
                frame[suffix]!=8'hff || frame[suffix+1]!=8'h14 ||
                frame[suffix+2]!=8'hfe || frame[suffix+3]!=8'ha1)
                $fatal(1,"invalid FUSB302B TX FIFO token sequence");
            if(header[15] || header[8] || header[5] || header[7:6]!=1)
                $fatal(1,"wrong PD revision, extended bit or sink/UFP roles");
            if(header[11:9]!=expected_sink_id)
                $fatal(1,"wrong MessageID: got %0d expected %0d",header[11:9],expected_sink_id);
            if(registers[3][1:0]!=(cc2_orientation ? 2 : 1))
                $fatal(1,"transmitter enabled on the wrong CC line");
            if(fail_next && !consumed_fail) begin
                consumed_fail=1; interrupt_a=interrupt_a|8'h10;
            end else begin
                expected_sink_id=expected_sink_id+3'd1;
                interrupt_a=interrupt_a|8'h04;
                // The PHY exposes the GoodCRC packet; it must not consume source MessageIDs.
                packet_header(16'h0161 | ({13'd0,header[11:9]}<<9)); packet_crc;
                if(kind==2 && objects==1) begin
                    object_value={frame[10],frame[9],frame[8],frame[7]};
                    ordinal=object_value[30:28];
                    if(ordinal==0 || ordinal>(include_twelve ? 6 : 5) || pdo_volts[ordinal]==0 ||
                        object_value[19:10]!=100 || object_value[9:0]!=100 ||
                        object_value[31] || object_value[27:24]!=1 || object_value[23:20]!=0 ||
                        (pdo_volts[ordinal]==9 && nine_current<100))
                        $fatal(1,"invalid fixed-PDO Request object %h",object_value);
                    request_count=request_count+1;
                    if(reject_next && !consumed_reject) begin
                        consumed_reject=1; control_message(4);
                    end else begin
                        requested_volts=pdo_volts[ordinal]; source_contract=1;
                        control_message(3); control_message(6);
                    end
                end else if(kind==4 && objects==1) sink_caps_count=sink_caps_count+1;
                else if(kind==4 && objects==0) reject_count=reject_count+1;
                else if(kind!=3 || objects!=0) $fatal(1,"unexpected outgoing PD message");
            end
        end
    endtask
    task write_register;
        input [7:0] address_value, value;
        integer k;
        begin
            if(address_value==8'h43) begin
                if(frame_length>=64) $fatal(1,"oversize TX FIFO write");
                frame[frame_length]=value; frame_length=frame_length+1;
            end else begin
                registers[address_value]=value;
                if(address_value==8'h0c && value[0]) begin
                    for(k=0;k<256;k=k+1) registers[k]=0;
                    registers[2]=3; registers[3]=8'h20;
                    head=0; tail=0; interrupt_a=0; source_id=0; expected_sink_id=0;
                    delay_caps=0; source_contract=0;
                end
                if(address_value==8'h0c && value[1]) begin
                    head=0; tail=0; interrupt_a=0;
                    if(physical_attach && registers[3][2]) delay_caps=CLK_HZ/500;
                end
                if(address_value==9 && value[6]) begin
                    hard_reset_count=hard_reset_count+1;
                    head=0; tail=0; interrupt_a=8'h08; expected_sink_id=0; source_id=0;
                    source_contract=0; delay_caps=CLK_HZ/50;
                end
            end
        end
    endtask
    function [7:0] read_register;
        input [7:0] address_value;
        reg active_measure;
        begin
            active_measure=cc2_orientation ? registers[2][3] : registers[2][2];
            case(address_value)
            8'h3e: begin read_register=interrupt_a; interrupt_a=0; end
            8'h3f,8'h42: read_register=0;
            8'h40: read_register=physical_attach ? (8'h80 | (active_measure ? 8'h03 : 8'h00)) : 0;
            8'h41: read_register=(head==tail ? 8'h20 : 0)|8'h08;
            8'h43: begin
                if(head==tail) $fatal(1,"read from empty FUSB302B RX FIFO");
                read_register=fifo[head%128]; head=head+1;
            end
            default: read_register=registers[address_value];
            endcase
        end
    endfunction
    initial begin
        requested_volts=5; request_count=0; sink_caps_count=0; reject_count=0; hard_reset_count=0;
        for(i=0;i<256;i=i+1) registers[i]=0;
        for(i=0;i<8;i=i+1) pdo_volts[i]=0;
    end
    always @(posedge clk) begin
        if(!reject_next) consumed_reject=0;
        if(!fail_next) consumed_fail=0;
        if(delay_caps>0) begin
            delay_caps=delay_caps-1;
            if(delay_caps==0 && physical_attach && !source_contract && registers[3][2]) begin
                source_capabilities;
                delay_caps=CLK_HZ/50; // Repeat every 20 ms until a contract.
            end
        end
    end
    always @(negedge sda) if(scl===1'b1) begin
        phase=ADDRESS; bit_count=0; shift=0; slave_low=0; frame_length=0;
    end
    always @(posedge sda) if(scl===1'b1) begin
        if(frame_length!=0) process_frame;
        phase=IDLE; slave_low=0; frame_length=0;
    end
    always @(posedge scl) begin
        if(phase==ADDRESS || phase==REGISTER || phase==WRITE) begin
            shift={shift[6:0],sda};
            if(bit_count==7) begin
                bit_count=0; ack_ok=1; ack_phase=0;
                if(phase==ADDRESS) begin
                    ack_ok=acknowledge && shift[7:1]==7'h22;
                    after_ack=!ack_ok ? WAIT_STOP : (shift[0] ? READ : REGISTER);
                end else if(phase==REGISTER) begin pointer=shift; after_ack=WRITE; end
                else begin
                    write_register(pointer,shift);
                    if(pointer!=8'h43) pointer=pointer+1'b1;
                    after_ack=WRITE;
                end
                phase=SLAVE_ACK;
            end else bit_count=bit_count+1;
        end else if(phase==SLAVE_ACK) ack_phase=1;
        else if(phase==READ) begin
            if(bit_count==7) begin phase=MASTER_ACK; bit_count=0; end
            else bit_count=bit_count+1;
        end else if(phase==MASTER_ACK) begin
            if(sda===1'b0) begin phase=READ; read_load=1; end
            else phase=WAIT_STOP;
        end
    end
    always @(negedge scl) begin
        if(phase==SLAVE_ACK) begin
            if(ack_phase==0) slave_low=ack_ok;
            else begin
                slave_low=0; phase=after_ack;
                if(phase==READ) begin
                    tx_byte=read_register(pointer);
                    if(pointer!=8'h43) pointer=pointer+1'b1;
                    slave_low=!tx_byte[7]; read_load=0; bit_count=0;
                end
            end
        end else if(phase==READ) begin
            if(read_load) begin
                tx_byte=read_register(pointer);
                if(pointer!=8'h43) pointer=pointer+1'b1;
                read_load=0; bit_count=0;
            end
            slave_low=!tx_byte[7-bit_count];
        end else slave_low=0;
    end
endmodule
