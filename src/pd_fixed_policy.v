`default_nettype none
// PD 2.0 fixed-PDO sink policy. Unit of REQUEST_CURRENT is 10 mA.
// Controls a packet transport; it never depends on software or an MCU.
module pd_fixed_policy #(
    parameter [9:0] REQUEST_CURRENT=10'd100,
    parameter integer CAPS_TIMEOUT_MS=620,
    parameter integer RESPONSE_TIMEOUT_MS=30,
    parameter integer TRANSITION_TIMEOUT_MS=500,
    parameter integer RESET_WAIT_MS=1000
)(
    input wire clk, rst, tick_ms, attached,
    input wire up_press, down_press,
    input wire [4:0] capabilities,
    input wire [14:0] positions,
    input wire rx_valid,
    input wire [4:0] rx_type,
    input wire [2:0] rx_count,
    input wire tx_ready, tx_done, tx_error, reset_event,
    output wire tx_valid,
    output wire [4:0] tx_type,
    output wire tx_has_data, tx_reset_ids,
    output wire [31:0] tx_object,
    output reg contract_valid, error,
    output reg [2:0] selected,
    output wire busy,
    (* fsm_encoding="binary" *) output reg [3:0] state
);
    localparam DETACHED=0, WAIT_CAPS=1, BUILD_REQUEST=2, SEND_REQUEST=3,
        WAIT_ACCEPT=4, WAIT_READY=5, READY=6, SEND_RESET=7, RESET_WAIT=8, FAILED=9;
    localparam OWN_REQUEST=0, OWN_REPLY=1, OWN_RESET=2;
    reg [2:0] goal;
    reg [4:0] supported;
    reg previous_valid;
    reg [10:0] timer;
    reg [1:0] reset_attempts;
    reg request_pending, reply_pending, hard_pending, waiting;
    reg [1:0] owner;
    reg [4:0] reply_type;
    reg reply_resets, reply_inflight_resets, reply_has_data;
    wire [2:0] position=positions[goal*3 +: 3];
    wire [31:0] request_object={1'b0,position,4'b0001,4'b0000,REQUEST_CURRENT,REQUEST_CURRENT};
    wire [31:0] sink_object={12'd0,10'd100,REQUEST_CURRENT};
    assign tx_valid=attached && !waiting && state!=FAILED &&
        (hard_pending || reply_pending || request_pending);
    assign tx_type=hard_pending ? 5'd31 : (reply_pending ? reply_type : 5'd2);
    assign tx_has_data=!hard_pending && (!reply_pending || reply_has_data);
    assign tx_object=reply_pending ? sink_object : request_object;
    assign tx_reset_ids=!hard_pending && reply_pending && reply_resets;
    assign busy=attached && state!=READY && state!=FAILED;
    integer n;
    reg [2:0] next_up, next_down, fallback;
    always @* begin
        next_up=selected; next_down=selected; fallback=0;
        // Descending scan leaves the nearest higher index; ascending leaves nearest lower.
        for(n=4;n>=0;n=n-1) begin
            if(n>selected && supported[n]) next_up=n[2:0];
            if(capabilities[n]) fallback=n[2:0];
        end
        for(n=0;n<5;n=n+1)
            if(n<selected && supported[n]) next_down=n[2:0];
    end
    task recover;
        begin
            contract_valid<=0; previous_valid<=0;
            request_pending<=0; reply_pending<=0; waiting<=0;
            if(reset_attempts<2) begin
                reset_attempts<=reset_attempts+1'b1;
                hard_pending<=1; state<=SEND_RESET; timer<=RESPONSE_TIMEOUT_MS[10:0];
            end else begin hard_pending<=0; state<=FAILED; error<=1; timer<=0; end
        end
    endtask
    always @(posedge clk) begin
        if(rst || !attached) begin
            state<=DETACHED; goal<=0; supported<=0; selected<=0;
            contract_valid<=0; previous_valid<=0; error<=0; timer<=0; reset_attempts<=0;
            request_pending<=0; reply_pending<=0; hard_pending<=0; waiting<=0;
            owner<=OWN_REQUEST; reply_type<=0; reply_resets<=0;
            reply_inflight_resets<=0; reply_has_data<=0;
        end else begin
            if(tick_ms && timer!=0) timer<=timer-1'b1;
            case(state)
            DETACHED: begin state<=WAIT_CAPS; timer<=CAPS_TIMEOUT_MS[10:0]; end
            BUILD_REQUEST: begin
                if(supported[goal] && position!=0) begin
                    request_pending<=1; state<=SEND_REQUEST; timer<=RESPONSE_TIMEOUT_MS[10:0];
                end else begin state<=FAILED; error<=1; contract_valid<=0; end
            end
            READY:
                if(!waiting && !reply_pending && (up_press ^ down_press)) begin
                    if((up_press && next_up!=selected) || (down_press && next_down!=selected)) begin
                        goal<=up_press ? next_up : next_down;
                        previous_valid<=contract_valid; contract_valid<=0; state<=BUILD_REQUEST;
                    end
                end
            RESET_WAIT:
                if(timer==0) begin state<=WAIT_CAPS; timer<=CAPS_TIMEOUT_MS[10:0]; end
            default: begin end
            endcase

            if(tx_valid && tx_ready) begin
                waiting<=1;
                if(hard_pending) begin hard_pending<=0; owner<=OWN_RESET; end
                else if(reply_pending) begin
                    reply_pending<=0; owner<=OWN_REPLY;
                    reply_inflight_resets<=reply_resets; reply_resets<=0;
                end else begin request_pending<=0; owner<=OWN_REQUEST; end
            end
            if(tx_done && waiting) begin
                waiting<=0;
                case(owner)
                OWN_REQUEST: begin state<=WAIT_ACCEPT; timer<=RESPONSE_TIMEOUT_MS[10:0]; end
                OWN_RESET: begin state<=RESET_WAIT; timer<=RESET_WAIT_MS[10:0]; end
                OWN_REPLY:
                    if(reply_inflight_resets) begin state<=WAIT_CAPS; timer<=CAPS_TIMEOUT_MS[10:0]; end
                default: begin end
                endcase
            end
            if(rx_valid) begin
                if(rx_count==0 && rx_type==13) begin // Soft_Reset: restart SOP message IDs.
                    contract_valid<=0; previous_valid<=0; request_pending<=0; hard_pending<=0;
                    waiting<=0; reply_pending<=1; reply_type<=3; reply_resets<=1; reply_has_data<=0;
                    state<=WAIT_CAPS; timer<=CAPS_TIMEOUT_MS[10:0];
                end else if(rx_count!=0 && rx_type==1) begin
                    if(state==WAIT_CAPS || state==READY) begin
                        supported<=capabilities; contract_valid<=0; previous_valid<=0;
                        goal<=capabilities[selected] ? selected : fallback;
                        if(capabilities==0) begin state<=FAILED; error<=1; end
                        else state<=BUILD_REQUEST;
                    end else if(state!=RESET_WAIT && state!=SEND_RESET && state!=FAILED) recover;
                end else if(rx_count==0) case(rx_type)
                3: if(state==WAIT_ACCEPT) begin state<=WAIT_READY; timer<=TRANSITION_TIMEOUT_MS[10:0]; end
                6: if(state==WAIT_READY) begin
                    selected<=goal; contract_valid<=1; previous_valid<=1;
                    state<=READY; timer<=0; reset_attempts<=0;
                end
                4,12: if(state==WAIT_ACCEPT) begin // Reject/Wait retain an existing contract.
                    request_pending<=0; timer<=0;
                    if(previous_valid) begin state<=READY; contract_valid<=1; end
                    else begin state<=FAILED; error<=1; contract_valid<=0; end
                end
                8,9,10,11: begin
                    if(reply_pending) recover;
                    else begin
                        reply_pending<=1; reply_type<=4;
                        reply_has_data<=rx_type==8; reply_resets<=0;
                    end
                end
                default: begin end
                endcase
            end
            if(!rx_valid && !tx_done && timer==0 &&
                (state==WAIT_CAPS || state==SEND_REQUEST || state==WAIT_ACCEPT ||
                 state==WAIT_READY || state==SEND_RESET)) recover;
            if(tx_error) recover;
            if(reset_event) begin
                contract_valid<=0; previous_valid<=0; request_pending<=0;
                reply_pending<=0; hard_pending<=0; waiting<=0;
                state<=RESET_WAIT; timer<=RESET_WAIT_MS[10:0];
            end
        end
    end
endmodule
