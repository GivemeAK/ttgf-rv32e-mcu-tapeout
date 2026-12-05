`default_nettype none

// 23LC512, SPI mode 0. The loader configures sequential mode before reset release.
module spi_ram (
    input wire clk, rst_n,
    input wire valid,
    input wire [15:0] addr,
    input wire [31:0] write_data,
    input wire [3:0] write_mask,
    output wire ready,
    output wire [31:0] read_data,
    output reg cs_n, sck, mosi,
    input wire miso
);
    localparam IDLE = 3'd0, RISE = 3'd1, FALL = 3'd2, GAP = 3'd3, DONE = 3'd4;
    reg [2:0] state;
    reg [55:0] shift_out;
    reg [31:0] shift_in;
    reg [5:0] bits_left;
    reg [1:0] lane;
    reg [3:0] pending;
    wire [31:0] data_shifted = write_data >> {lane, 3'b0};
    wire [15:0] byte_address = addr + {14'b0, lane};

    assign ready = state == DONE;
    assign read_data = {shift_in[7:0], shift_in[15:8], shift_in[23:16], shift_in[31:24]};

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            bits_left <= 0;
            lane <= 0;
            pending <= 0;
            cs_n <= 1'b1;
            sck <= 1'b0;
            mosi <= 1'b0;
        end else case (state)
            IDLE: if (valid) begin
                shift_in <= 0;
                if (write_mask == 0) begin
                    pending <= 0;
                    shift_out <= {8'h03, addr, 32'b0};
                    bits_left <= 56;
                    cs_n <= 1'b0;
                    mosi <= 1'b0; // MSB of READ command
                    state <= RISE;
                end else begin
                    pending <= write_mask;
                    lane <= 0;
                    state <= GAP;
                end
            end
            RISE: begin
                shift_in <= {shift_in[30:0], miso};
                sck <= 1'b1;
                state <= FALL;
            end
            FALL: begin
                shift_out <= {shift_out[54:0], 1'b0};
                bits_left <= bits_left - 1'b1;
                sck <= 1'b0;
                mosi <= shift_out[54];
                if (bits_left != 1) state <= RISE;
                else begin
                    cs_n <= 1'b1;
                    if (pending == 0) state <= DONE;
                    else state <= GAP;
                end
            end
            // One transaction per written byte preserves arbitrary byte enables.
            GAP: begin
                if (pending[lane]) begin
                    shift_out <= {8'h02, byte_address, data_shifted[7:0], 24'b0};
                    bits_left <= 32;
                    cs_n <= 1'b0;
                    mosi <= 1'b0; // MSB of WRITE command
                    state <= RISE;
                end else if (lane == 3) state <= DONE;
                if (!pending[lane] || lane != 3) begin
                    pending[lane] <= 0;
                    lane <= lane + 1'b1;
                end else begin
                    pending <= 0;
                end
            end
            DONE: state <= IDLE;
            default: state <= IDLE;
        endcase
    end
endmodule
