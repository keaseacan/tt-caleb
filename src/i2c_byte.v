`default_nettype none
// Open-drain, single-master I2C byte engine. Commands: START, STOP, WRITE, READ.
// SCL is sampled so a slave can stretch it. A stuck bus produces an error.
module i2c_byte #(
    parameter integer CLK_HZ = 10000000,
    parameter integer I2C_HZ = 100000,
    parameter integer TIMEOUT_MS = 2
)(
    input wire clk, rst, tick_ms, go,
    input wire [1:0] command,
    input wire [7:0] data_in,
    input wire read_nack,
    input wire scl_in, sda_in,
    output reg scl_low, sda_low,
    output reg busy, done, error,
    output wire [7:0] data_out
);
    localparam integer DIV = (CLK_HZ + 4*I2C_HZ-1)/(4*I2C_HZ);
    localparam integer DW = (DIV > 1) ? $clog2(DIV) : 1;
    localparam integer TW = (TIMEOUT_MS > 1) ? $clog2(TIMEOUT_MS) : 1;
    localparam integer DIV_LAST = DIV-1;
    localparam integer TIMEOUT_LAST = TIMEOUT_MS-1;
    reg [DW-1:0] divider;
    reg [TW-1:0] timeout_count;
    // These are a sampled command and a phase counter, not independent FSMs.
    // Keep their literal binary values through synthesis.
    (* fsm_encoding="none" *) reg [1:0] op,phase;
    reg [3:0] bit_index;
    reg [7:0] shift;
    // A completed read remains in shift until the next command is accepted.
    // done qualifies this value, avoiding a duplicate byte register.
    assign data_out=shift;
    reg nack;
    reg [1:0] scl_sync, sda_sync;
    wire wait_high = busy && phase == 2 && !scl_sync[1];
    always @(posedge clk) begin
        scl_sync <= {scl_sync[0], scl_in};
        sda_sync <= {sda_sync[0], sda_in};
        done <= 0;
        if (rst) begin
            scl_sync <= 3; sda_sync <= 3;
            scl_low <= 0; sda_low <= 0;
            busy <= 0; error <= 0;
            divider <= 0; timeout_count <= 0;
            op <= 0; phase <= 0; bit_index <= 0; shift <= 0; nack <= 0;
        end else if (!busy) begin
            if (go) begin
                busy <= 1; error <= 0; divider <= 0; timeout_count <= 0;
                op <= command; phase <= 0; bit_index <= 0;
                shift <= data_in; nack <= read_nack;
            end
        end else if (wait_high) begin
            // Two shared millisecond ticks allow at least 1 ms of stretching,
            // without a separate full-clock-rate timeout counter per engine.
            if(tick_ms) begin
                if (timeout_count == TIMEOUT_LAST[TW-1:0]) begin
                    busy <= 0; done <= 1; error <= 1;
                    scl_low <= 0; sda_low <= 0;
                end else timeout_count <= timeout_count + 1'b1;
            end
        end else begin
            timeout_count <= 0;
            if (divider != DIV_LAST[DW-1:0]) divider <= divider + 1'b1;
            else begin
                divider <= 0;
                case (op)
                0: case (phase) // START or repeated START
                    0: begin scl_low <= 1; sda_low <= 0; phase <= 1; end
                    1: begin scl_low <= 0; phase <= 2; end
                    2: begin
                        if (!sda_sync[1]) begin
                            // A reset can interrupt a slave-driven read bit.
                            // In this single-master bus, clock out at most nine
                            // bits until SDA releases, then issue a fresh START.
                            if (bit_index==9) begin
                                busy <= 0; done <= 1; error <= 1;
                            end else begin
                                bit_index<=bit_index+1'b1; phase<=0;
                            end
                        end else begin sda_low <= 1; phase <= 3; end
                    end
                    3: begin scl_low <= 1; busy <= 0; done <= 1; end
                endcase
                1: case (phase) // STOP
                    0: begin scl_low <= 1; sda_low <= 1; phase <= 1; end
                    1: begin scl_low <= 0; phase <= 2; end
                    2: begin sda_low <= 0; phase <= 3; end
                    3: begin busy <= 0; done <= 1; end
                endcase
                default: case (phase)
                    0: begin
                        scl_low <= 1;
                        if (bit_index == 8) sda_low <= (op == 3) && !nack;
                        else sda_low <= (op == 2) && !shift[7];
                        phase <= 1;
                    end
                    1: begin scl_low <= 0; phase <= 2; end
                    2: begin
                        if (bit_index == 8) begin
                            if (op == 2 && sda_sync[1]) error <= 1;
                        end else if (op == 3) shift <= {shift[6:0], sda_sync[1]};
                        phase <= 3;
                    end
                    3: begin
                        scl_low <= 1;
                        if (bit_index == 8) begin
                            sda_low <= 0; busy <= 0; done <= 1;
                        end else begin
                            bit_index <= bit_index + 1'b1;
                            if (op == 2) shift <= {shift[6:0], 1'b0};
                            phase <= 0;
                        end
                    end
                endcase
                endcase
            end
        end
    end
endmodule
