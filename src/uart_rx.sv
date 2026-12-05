`default_nettype none

module uart_rx #(
    parameter integer CLK_HZ = 8_000_000,
    parameter integer BAUD = 115_200
) (
    input wire clk, rst_n, serial_in, pop, clear_overrun,
    output wire [7:0] data,
    output wire available,
    output reg overrun
);
    localparam integer BIT_TICKS = (CLK_HZ + BAUD / 2) / BAUD;
    localparam integer TICK_WIDTH = $clog2(BIT_TICKS);
    localparam [1:0] IDLE = 0, START = 1, DATA = 2, STOP = 3;
    reg [1:0] state;
    reg sync_in, sampled_in;
    reg [TICK_WIDTH-1:0] ticks;
    reg [2:0] bit_index, used;
    reg [7:0] shift;
    reg [7:0] fifo [0:3];
    reg [1:0] head, tail;
    wire consume = pop && available;
    wire received = state == STOP && ticks == 0 && sampled_in;
    wire enqueue = received && (used != 3'd4 || consume);
    assign available = used != 0;
    assign data = available ? fifo[head] : 8'b0;

    always @(posedge clk) begin
        if (!rst_n) begin
            sync_in <= 1;
            sampled_in <= 1;
            state <= IDLE;
            ticks <= 0;
            bit_index <= 0;
            head <= 0;
            tail <= 0;
            used <= 0;
            overrun <= 0;
        end else begin
            sync_in <= serial_in;
            sampled_in <= sync_in;
            if (clear_overrun) overrun <= 0;
            if (received && !enqueue) overrun <= 1;
            if (consume) head <= head + 1'b1;
            if (enqueue) begin
                fifo[tail] <= shift;
                tail <= tail + 1'b1;
            end
            case ({enqueue, consume})
                2'b10: used <= used + 1'b1;
                2'b01: used <= used - 1'b1;
                default: ;
            endcase
            if (state == IDLE) begin
                if (!sampled_in) begin
                    ticks <= TICK_WIDTH'(BIT_TICKS / 2 - 1);
                    state <= START;
                end
            end else if (ticks != 0) ticks <= ticks - 1'b1;
            else begin
                ticks <= TICK_WIDTH'(BIT_TICKS - 1);
                case (state)
                    START: begin
                        bit_index <= 0;
                        state <= sampled_in ? IDLE : DATA;
                    end
                    DATA: begin
                        shift <= {sampled_in, shift[7:1]};
                        bit_index <= bit_index + 1'b1;
                        if (bit_index == 7) state <= STOP;
                    end
                    default: state <= IDLE;
                endcase
            end
        end
    end
endmodule
