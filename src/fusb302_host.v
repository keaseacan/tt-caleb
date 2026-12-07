`default_nettype none
// Minimal PD 2.0 sink host for FUSB302BMPX (I2C 0x22).
// Hardware AUTO_CRC and AUTO_RETRY handle the short physical-layer deadlines.
// Only SOP packets and fixed 5/9/12/15/20 V PDOs are exposed to the policy.
module fusb302_host #(
    parameter integer CLK_HZ=10000000,
    parameter integer I2C_HZ=100000,
    parameter integer ATTACH_MS=100,
    parameter [9:0] REQUEST_CURRENT=10'd100
)(
    input wire clk, rst, tick_ms,
    input wire scl_in, sda_in,
    output wire scl_low, sda_low,
    output reg attached, orientation_cc2, fault,
    input wire tx_valid,
    output wire tx_ready,
    input wire [4:0] tx_type,
    input wire tx_has_data, tx_reset_ids,
    input wire [31:0] tx_object,
    output reg tx_done, tx_error, reset_event,
    output reg rx_valid,
    output wire [4:0] rx_type,
    output wire [2:0] rx_count,
    output wire [4:0] capabilities,
    output reg [14:0] positions
);
    localparam INIT=0, WAIT_VBUS=1, SCAN1=2, SETTLE1=3, READ1=4,
      SCAN2=5, SETTLE2=6, READ2=7, SELECT_CC=8, ENABLE_PD=9,
      RESET_PD=10, IDLE=11, POLL=12, RX_HEADER=13, RX_BODY=14,
      TX_FRAME=15, HARD_RESET=16, FAILED=17;
    (* fsm_encoding="binary" *) reg [4:0] state;
    reg [3:0] init_step;
    reg launched, bus_go, bus_read;
    reg [7:0] bus_reg, bus_write;
    reg [5:0] bus_length;
    wire [5:0] bus_index, read_index;
    wire [7:0] bus_data;
    wire bus_read_valid, bus_busy, bus_done, bus_error;
    reg [7:0] status0, status1, interrupt_a, interrupt_main;
    reg cc1_present, candidate_valid, candidate_cc2;
    reg [7:0] attach_age;
    reg [1:0] settle;
    reg poll_due, in_flight;
    reg [4:0] tx_age;
    reg [2:0] message_id, last_rx_id;
    reg rx_seen;
    reg [15:0] out_header, in_header;
    reg [31:0] out_object;
    reg current_low_ge, current_ok, pdo_known;
    reg [2:0] pdo_index;
    reg out_has_data;
    reg [7:0] token;
    wire [4:0] payload_bytes = {in_header[14:12],2'b00};
    wire valid_packet = token[7:5]==3'b111 && !in_header[15] && in_header[8];
    wire soft_reset = in_header[14:12]==0 && in_header[4:0]==13;
    wire duplicate = rx_seen && last_rx_id==in_header[11:9] && !soft_reset;
    wire is_goodcrc = in_header[14:12]==0 && in_header[4:0]==1;
    wire source_caps = valid_packet && !duplicate &&
        in_header[4:0]==1 && in_header[14:12]!=0;
    // The header stays stable until the next packet; rx_valid qualifies it.
    assign rx_type=in_header[4:0];
    assign rx_count=in_header[14:12];
    genvar slot;
    generate for(slot=0;slot<5;slot=slot+1) begin: offer_valid
        assign capabilities[slot]=positions[slot*3 +: 3]!=0;
    end endgenerate
    assign tx_ready = state==IDLE && (!in_flight || tx_type==31) && !poll_due && !launched;

    i2c_register #(.CLK_HZ(CLK_HZ),.I2C_HZ(I2C_HZ)) registers (
        .clk(clk),.rst(rst),.tick_ms(tick_ms),.go(bus_go),.read_transaction(bus_read),
        .register_address(bus_reg),.length(bus_length),.write_data(bus_write),
        .index(bus_index),.read_index(read_index),.read_data(bus_data),
        .read_valid(bus_read_valid),.busy(bus_busy),.done(bus_done),.error(bus_error),
        .scl_in(scl_in),.sda_in(sda_in),.scl_low(scl_low),.sda_low(sda_low)
    );
    always @* begin
        bus_read=0; bus_reg=0; bus_length=1; bus_write=0;
        case(state)
        INIT: case(init_step)
            0: begin bus_reg=8'h0c; bus_write=1; end
            1: begin bus_reg=8'h0b; bus_write=8'h0f; end
            2: begin bus_reg=8'h02; bus_write=3; end
            3: begin bus_reg=8'h06; bus_write=4; end
            4: begin bus_reg=8'h09; bus_write=7; end
            5: begin bus_reg=8'h07; bus_write=4; end
            6: begin bus_reg=8'h03; bus_write=8'h20; end
            7: begin bus_reg=8'h08; bus_write=0; end
            default: begin bus_reg=8'h0a; bus_write=0; end
        endcase
        WAIT_VBUS,READ1,READ2: begin bus_read=1; bus_reg=8'h40; end
        SCAN1: begin bus_reg=2; bus_write=7; end
        SCAN2: begin bus_reg=2; bus_write=11; end
        SELECT_CC: begin bus_reg=2; bus_write=orientation_cc2 ? 11 : 7; end
        ENABLE_PD: begin bus_reg=3; bus_write=orientation_cc2 ? 8'h26 : 8'h25; end
        RESET_PD: begin bus_reg=8'h0c; bus_write=2; end
        POLL: begin bus_read=1; bus_reg=8'h3e; bus_length=5; end
        RX_HEADER: begin bus_read=1; bus_reg=8'h43; bus_length=3; end
        RX_BODY: begin bus_read=1; bus_reg=8'h43; bus_length={1'b0,payload_bytes}+6'd4; end
        HARD_RESET: begin bus_reg=9; bus_write=8'h47; end
        TX_FRAME: begin
            bus_reg=8'h43; bus_length=out_has_data ? 15 : 11;
            case(bus_index)
            0,1,2: bus_write=8'h12;
            3: bus_write=8'h13;
            4: bus_write=out_has_data ? 8'h86 : 8'h82;
            5: bus_write=out_header[7:0];
            6: bus_write=out_header[15:8];
            default:
                if(out_has_data && bus_index<11) case(bus_index[1:0])
                    3: bus_write=out_object[7:0];
                    0: bus_write=out_object[15:8];
                    1: bus_write=out_object[23:16];
                    2: bus_write=out_object[31:24];
                endcase
                else case(bus_index-(out_has_data ? 11 : 7))
                    0: bus_write=8'hff;
                    1: bus_write=8'h14;
                    2: bus_write=8'hfe;
                    default: bus_write=8'ha1;
                endcase
            endcase
        end
        default: begin end
        endcase
    end
    wire transaction_state = state==INIT || state==WAIT_VBUS || state==SCAN1 ||
        state==READ1 || state==SCAN2 || state==READ2 || state==SELECT_CC ||
        state==ENABLE_PD || state==RESET_PD || state==POLL || state==RX_HEADER ||
        state==RX_BODY || state==TX_FRAME || state==HARD_RESET;

    // Transaction data is overwritten before use; only the control state needs
    // reset. Avoid distributing reset through every byte/header data register.
    always @(posedge clk) begin
        if(bus_read_valid) begin
            if(state==WAIT_VBUS || state==READ1 || state==READ2) status0<=bus_data;
            if(state==POLL) case(read_index)
                0: interrupt_a<=bus_data;
                2: status0<=bus_data;
                3: status1<=bus_data;
                4: interrupt_main<=bus_data;
                default: begin end
            endcase
            if(state==RX_HEADER) case(read_index)
                0: token<=bus_data;
                1: in_header[7:0]<=bus_data;
                2: in_header[15:8]<=bus_data;
                default: begin end
            endcase
            if(state==RX_BODY && source_caps && read_index<{1'b0,payload_bytes}) begin
                case(read_index[1:0])
                    0: current_low_ge<=bus_data>=REQUEST_CURRENT[7:0];
                    1: begin
                        current_ok<=bus_data[1:0]>REQUEST_CURRENT[9:8] ||
                            (bus_data[1:0]==REQUEST_CURRENT[9:8] && current_low_ge);
                        // The low six voltage bits distinguish our five values.
                        pdo_known<=1;
                        case(bus_data[7:2])
                            36: pdo_index<=0;
                            52: pdo_index<=1;
                            48: pdo_index<=2;
                            44: pdo_index<=3;
                            16: pdo_index<=4;
                            default: begin pdo_index<=0; pdo_known<=0; end
                        endcase
                    end
                    2: case(pdo_index)
                        0: pdo_known<=pdo_known && bus_data[3:0]==1;
                        1: pdo_known<=pdo_known && bus_data[3:0]==2;
                        2: pdo_known<=pdo_known && bus_data[3:0]==3;
                        3: pdo_known<=pdo_known && bus_data[3:0]==4;
                        4: pdo_known<=pdo_known && bus_data[3:0]==6;
                        default: pdo_known<=0;
                    endcase
                    default: begin end
                endcase
            end
        end
        if(state==IDLE && !launched && attached && !poll_due && tx_valid && tx_ready) begin
            out_has_data<=tx_has_data; out_object<=tx_object;
            out_header<={1'b0,2'b00,tx_has_data,
                (tx_reset_ids ? 3'b000 : message_id),1'b0,2'b01,1'b0,tx_type};
        end
    end

    always @(posedge clk) begin
        bus_go<=0; tx_done<=0; tx_error<=0; rx_valid<=0; reset_event<=0;
        if(rst) begin
            state<=INIT; init_step<=0; launched<=0; bus_go<=0;
            attached<=0; orientation_cc2<=0; fault<=0;
            cc1_present<=0; candidate_valid<=0; candidate_cc2<=0; attach_age<=0;
            settle<=0; poll_due<=0; in_flight<=0; tx_age<=0;
            message_id<=0; last_rx_id<=0; rx_seen<=0;
            positions<=0;
        end else begin
            if(tick_ms) begin
                poll_due<=1;
                if(candidate_valid && attach_age<ATTACH_MS[7:0]) attach_age<=attach_age+1'b1;
                if(in_flight && tx_age<20) tx_age<=tx_age+1'b1;
                if(settle!=0) settle<=settle-1'b1;
            end
            if(bus_read_valid && state==RX_BODY && source_caps &&
                read_index<{1'b0,payload_bytes} && read_index[1:0]==3 &&
                bus_data[7:6]==0 && current_ok && pdo_known) begin
                case(pdo_index)
                    0: positions[2:0]<=read_index[4:2]+3'd1;
                    1: positions[5:3]<=read_index[4:2]+3'd1;
                    2: positions[8:6]<=read_index[4:2]+3'd1;
                    3: positions[11:9]<=read_index[4:2]+3'd1;
                    4: positions[14:12]<=read_index[4:2]+3'd1;
                    default: begin end
                endcase
            end
            if(transaction_state && !launched && !bus_busy && !bus_go) begin
                bus_go<=1; launched<=1;
                if(state==POLL || state==WAIT_VBUS) poll_due<=0;
            end
            if(launched && bus_done) begin
                launched<=0;
                if(bus_error) begin
                    state<=FAILED; attached<=0; fault<=1; in_flight<=0; tx_error<=1;
                end else case(state)
                INIT:
                    if(init_step==8) state<=WAIT_VBUS;
                    else init_step<=init_step+1'b1;
                WAIT_VBUS:
                    if(status0[7]) state<=SCAN1;
                    else state<=IDLE;
                SCAN1: begin settle<=2; state<=SETTLE1; end
                READ1: begin cc1_present<=status0[7] && status0[1:0]!=0; state<=SCAN2; end
                SCAN2: begin settle<=2; state<=SETTLE2; end
                READ2: begin
                    if(status0[7] && (cc1_present ^ (status0[1:0]!=0))) begin
                        if(!candidate_valid || candidate_cc2!=(status0[1:0]!=0)) begin
                            candidate_valid<=1; candidate_cc2<=status0[1:0]!=0; attach_age<=0;
                            state<=SCAN1;
                        end else if(attach_age>=ATTACH_MS[7:0]) begin
                            orientation_cc2<=candidate_cc2; state<=SELECT_CC;
                        end else state<=SCAN1;
                    end else begin candidate_valid<=0; attach_age<=0; state<=WAIT_VBUS; end
                end
                SELECT_CC: state<=ENABLE_PD;
                ENABLE_PD: state<=RESET_PD;
                RESET_PD: begin
                    attached<=1; message_id<=0; rx_seen<=0; in_flight<=0; state<=IDLE;
                end
                POLL: begin
                    poll_due<=0;
                    if(!status0[7]) begin
                        attached<=0; candidate_valid<=0; attach_age<=0; in_flight<=0;
                        rx_seen<=0; message_id<=0; init_step<=0; state<=INIT;
                    end else if(interrupt_a[0] || interrupt_a[3]) begin
                        reset_event<=1; in_flight<=0; rx_seen<=0; message_id<=0; state<=RESET_PD;
                    end else if(interrupt_a[4] || interrupt_a[5] || interrupt_main[1] || status1[4]) begin
                        tx_error<=1; in_flight<=0; state<=IDLE;
                    end else begin
                        if(in_flight && interrupt_a[2]) begin
                            tx_done<=1; message_id<=message_id+1'b1; in_flight<=0;
                        end else if(in_flight && tx_age>=20) begin tx_error<=1; in_flight<=0; end
                        if(!status1[5]) state<=RX_HEADER;
                        else state<=IDLE;
                    end
                end
                RX_HEADER: begin
                    // Build the new offer in place. The policy only consumes it
                    // when rx_valid is asserted after the complete packet.
                    if(source_caps) positions<=0;
                    state<=RX_BODY;
                end
                RX_BODY: begin
                    if(valid_packet && !duplicate && !is_goodcrc) begin
                        rx_valid<=1;
                        if(soft_reset) begin rx_seen<=0; message_id<=0; in_flight<=0; end
                        else begin rx_seen<=1; last_rx_id<=in_header[11:9]; end
                    end
                    state<=IDLE; poll_due<=1;
                end
                TX_FRAME: begin in_flight<=1; tx_age<=0; state<=IDLE; poll_due<=1; end
                HARD_RESET: begin
                    in_flight<=0; message_id<=0; rx_seen<=0; tx_done<=1; state<=IDLE;
                end
                default: state<=IDLE;
                endcase
            end
            if(state==SETTLE1 && settle==0) state<=READ1;
            if(state==SETTLE2 && settle==0) state<=READ2;
            if(state==IDLE && !launched) begin
                if(!attached) begin
                    if(poll_due) state<=WAIT_VBUS;
                end else if(poll_due) state<=POLL;
                else if(tx_valid && tx_ready) begin
                    if(tx_reset_ids) begin message_id<=0; rx_seen<=0; end
                    state<=tx_type==31 ? HARD_RESET : TX_FRAME;
                end
            end
        end
    end
    // Reserved/status bits intentionally not consumed by this sink-only host.
    wire _unused = &{status0[6:2],status1[7:6],status1[3:0],interrupt_a[7:6],
        interrupt_a[1],interrupt_main[7:2],interrupt_main[0],in_header[7:5],
        token[4:0],1'b0};
endmodule
