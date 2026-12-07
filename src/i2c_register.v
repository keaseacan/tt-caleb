`default_nettype none
// Register reads use a repeated START. FIFO access holds register 0x43;
// the FUSB302B itself provides the documented FIFO non-increment behaviour.
module i2c_register #(
    parameter integer CLK_HZ = 10000000,
    parameter integer I2C_HZ = 100000,
    parameter [6:0] ADDRESS = 7'h22
)(
    input wire clk, rst, go, read_transaction,
    input wire [7:0] register_address,
    input wire [5:0] length,
    input wire [7:0] write_data,
    output reg [5:0] index, read_index,
    output reg [7:0] read_data,
    output reg read_valid, busy, done, error,
    input wire scl_in, sda_in,
    output wire scl_low, sda_low
);
    localparam START=0, ADDRESS_W=1, REGISTER=2, RESTART=3, ADDRESS_R=4,
               DATA=5, STOP=6;
    reg [2:0] state;
    reg issued, reading;
    reg [7:0] reg_address;
    reg [5:0] count;
    reg byte_go;
    reg [1:0] byte_command;
    reg [7:0] byte_in;
    wire byte_busy, byte_done, byte_error;
    wire [7:0] byte_out;
    wire final_byte = index == count-1;
    i2c_byte #(.CLK_HZ(CLK_HZ), .I2C_HZ(I2C_HZ)) engine (
        .clk(clk), .rst(rst), .go(byte_go), .command(byte_command),
        .data_in(byte_in), .read_nack(final_byte),
        .scl_in(scl_in), .sda_in(sda_in), .scl_low(scl_low), .sda_low(sda_low),
        .busy(byte_busy), .done(byte_done), .error(byte_error), .data_out(byte_out)
    );
    always @(posedge clk) begin
        byte_go <= 0; done <= 0; read_valid <= 0;
        if (rst) begin
            state <= START; issued <= 0; reading <= 0; reg_address <= 0; count <= 0;
            index <= 0; read_index <= 0; read_data <= 0; busy <= 0; error <= 0;
            byte_go <= 0; byte_command <= 0; byte_in <= 0;
        end else if (!busy) begin
            if (go) begin
                reading <= read_transaction; reg_address <= register_address;
                count <= length; index <= 0; busy <= 1; error <= 0;
                state <= START; issued <= 0;
            end
        end else if (!issued && !byte_busy && !byte_go) begin
            issued <= 1; byte_go <= 1;
            case (state)
                START, RESTART: begin byte_command <= 0; byte_in <= 0; end
                STOP: begin byte_command <= 1; byte_in <= 0; end
                ADDRESS_W: begin byte_command <= 2; byte_in <= {ADDRESS,1'b0}; end
                ADDRESS_R: begin byte_command <= 2; byte_in <= {ADDRESS,1'b1}; end
                REGISTER: begin byte_command <= 2; byte_in <= reg_address; end
                default: begin byte_command <= reading ? 3 : 2; byte_in <= write_data; end
            endcase
        end else if (issued && byte_done) begin
            issued <= 0;
            if (state == STOP) begin
                busy <= 0; done <= 1;
                if (byte_error) error <= 1;
            end else if (byte_error) begin
                error <= 1; state <= STOP;
            end else case (state)
                START: state <= ADDRESS_W;
                ADDRESS_W: state <= REGISTER;
                REGISTER: state <= (count == 0) ? STOP : (reading ? RESTART : DATA);
                RESTART: state <= ADDRESS_R;
                ADDRESS_R: state <= DATA;
                DATA: begin
                    if (reading) begin
                        read_data <= byte_out; read_index <= index; read_valid <= 1;
                    end
                    if (final_byte) state <= STOP;
                    else index <= index + 1'b1;
                end
                default: state <= STOP;
            endcase
        end
    end
endmodule
