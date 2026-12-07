`default_nettype none
module button_debounce #(
    parameter integer DEBOUNCE_MS=20
)(
    input wire clk, rst, tick_ms, button,
    output reg press,
    output reg stable
);
    localparam integer W=(DEBOUNCE_MS>1) ? $clog2(DEBOUNCE_MS+1) : 1;
    localparam integer LAST=DEBOUNCE_MS-1;
    reg [1:0] sync;
    reg [W-1:0] age;
    always @(posedge clk) begin
        sync<={sync[0],button}; press<=0;
        if(rst) begin sync<=0; stable<=0; age<=0; end
        else if(tick_ms) begin
            if(sync[1]==stable) age<=0;
            else if(age==LAST[W-1:0]) begin
                stable<=sync[1]; age<=0; press<=sync[1];
            end else age<=age+1'b1;
        end
    end
endmodule
