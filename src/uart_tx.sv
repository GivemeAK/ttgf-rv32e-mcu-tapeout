`timescale 1ns/1ps

module uart_tx #(
    parameter integer CLK_HZ = 50_000_000,
    parameter integer BAUD   = 115_200
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,
    input  wire [7:0] data,
    output reg        tx,
    output reg        busy,
    output reg        done
);

    localparam integer BAUD_DIV = (CLK_HZ + (BAUD / 2)) / BAUD;

    localparam integer COUNT_WIDTH = (BAUD_DIV > 1) ? $clog2(BAUD_DIV) : 1;
    reg [COUNT_WIDTH-1:0] baud_count;
    reg [3:0]  bit_index;
    reg [9:0]  frame;

    always @(posedge clk) begin
        if (rst) begin
            tx <= 1'b1;
            busy <= 1'b0;
            done <= 1'b0;
            baud_count <= 0;
            bit_index <= 4'd0;
            frame <= 10'h3ff;
        end else begin
            done <= 1'b0;

            if (!busy) begin
                tx <= 1'b1;
                if (start) begin
                    frame <= {1'b1, data, 1'b0};
                    tx <= 1'b0;
                    busy <= 1'b1;
                    baud_count <= 0;
                    bit_index <= 4'd0;
                end
            end else if (baud_count == (BAUD_DIV - 1)) begin
                baud_count <= 0;
                if (bit_index == 4'd9) begin
                    tx <= 1'b1;
                    busy <= 1'b0;
                    done <= 1'b1;
                end else begin
                    bit_index <= bit_index + 1'b1;
                    tx <= frame[bit_index + 1'b1];
                end
            end else begin
                baud_count <= baud_count + 1'b1;
            end
        end
    end

endmodule
