`default_nettype none

// TX-only post-mortem packet. It is triggered once after the CPU enters the
// fatal HALT state and shares the application UART transmitter.
module debug_uart_packet (
    input wire clk,
    input wire rst,
    input wire trigger,
    input wire [2:0] fault,
    input wire [31:0] pc,
    input wire [31:0] instruction,
    input wire [31:0] memory_address,
    input wire [2:0] core_state,
    input wire tx_busy,
    input wire tx_done,
    output reg start,
    output reg [7:0] data
);
    localparam [3:0] LAST_BYTE = 4'd15;

    reg active;
    reg pending;
    reg trigger_previous;
    reg [3:0] index;

    wire [7:0] checksum =
        8'hA5 ^ 8'h5A ^ 8'h01 ^ {5'b0, fault} ^
        pc[7:0] ^ pc[15:8] ^ pc[23:16] ^
        instruction[7:0] ^ instruction[15:8] ^
        instruction[23:16] ^ instruction[31:24] ^
        memory_address[7:0] ^ memory_address[15:8] ^
        memory_address[23:16] ^ {5'b0, core_state};

    function [7:0] packet_byte;
        input [3:0] byte_index;
        begin
            case (byte_index)
                4'd0: packet_byte = 8'hA5;
                4'd1: packet_byte = 8'h5A;
                4'd2: packet_byte = 8'h01;
                4'd3: packet_byte = {5'b0, fault};
                4'd4: packet_byte = pc[7:0];
                4'd5: packet_byte = pc[15:8];
                4'd6: packet_byte = pc[23:16];
                4'd7: packet_byte = instruction[7:0];
                4'd8: packet_byte = instruction[15:8];
                4'd9: packet_byte = instruction[23:16];
                4'd10: packet_byte = instruction[31:24];
                4'd11: packet_byte = memory_address[7:0];
                4'd12: packet_byte = memory_address[15:8];
                4'd13: packet_byte = memory_address[23:16];
                4'd14: packet_byte = {5'b0, core_state};
                default: packet_byte = checksum;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        start <= 1'b0;
        if (rst) begin
            active <= 1'b0;
            pending <= 1'b0;
            trigger_previous <= 1'b0;
            index <= 4'b0;
            data <= 8'b0;
        end else begin
            trigger_previous <= trigger;
            if (trigger && !trigger_previous)
                pending <= 1'b1;

            if (!active && pending && !tx_busy) begin
                active <= 1'b1;
                pending <= 1'b0;
                index <= 4'b0;
                data <= packet_byte(4'b0);
                start <= 1'b1;
            end else if (active && tx_done) begin
                if (index == LAST_BYTE) begin
                    active <= 1'b0;
                end else begin
                    index <= index + 1'b1;
                    data <= packet_byte(index + 1'b1);
                    start <= 1'b1;
                end
            end
        end
    end
endmodule

`default_nettype wire
