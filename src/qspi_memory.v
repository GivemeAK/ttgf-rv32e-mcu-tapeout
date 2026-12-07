`default_nettype none

// W25Q128JV EB (1-4-4), APS6404L EB/38 (1-4-4, SPI command mode).
module qspi_memory #(
    parameter integer CLK_HZ = 8_000_000,
    parameter integer SCK_HZ = 4_000_000
) (
    input wire clk, rst_n, valid, flash, instruction_fetch, power_ready,
    input wire [23:0] addr,
    input wire [31:0] write_data,
    input wire [3:0] write_mask,
    output wire ready,
    output reg initialized,
    output wire [31:0] read_data,
    output reg flash_cs_n, ram_cs_n, sck,
    input wire [3:0] dq_in,
    output wire [3:0] dq_out,
    output reg [3:0] dq_oe
);
    localparam IDLE=3'd0, CMD=3'd1, ADDRESS=3'd2, DUMMY=3'd3,
               DATA=3'd4, STOP=3'd5, DONE=3'd7;
    localparam integer HALF_DIV_RAW = CLK_HZ / (2 * SCK_HZ);
    localparam integer HALF_DIV = (HALF_DIV_RAW < 1) ? 1 : HALF_DIV_RAW;
    localparam integer HALF_WIDTH = (HALF_DIV < 2) ? 1 : $clog2(HALF_DIV);
    reg [2:0] state;
    reg [HALF_WIDTH-1:0] half_count;
    reg reset_enabled;
    reg [5:0] left;
    reg [7:0] command;
    reg [23:0] address_shift;
    reg [31:0] rx;
    reg [1:0] lane;
    wire writing = write_mask != 0;
    // The core holds the aligned address, data and mask stable until ready.
    // SB, SH and SW produce one contiguous run of 1, 2 or 4 enabled lanes.
    wire [1:0] first_lane = write_mask[0] ? 2'd0 :
                            write_mask[1] ? 2'd1 :
                            write_mask[2] ? 2'd2 : 2'd3;
    wire [5:0] write_nibbles = (&write_mask) ? 6'd8 :
                               ((&write_mask[3:2]) || (&write_mask[1:0])) ? 6'd4 : 6'd2;
    wire [7:0] write_byte = write_data[{lane, 3'b0} +: 8];
    reg filling;
    reg [1:0] line_valid;
    reg [19:0] line_tag [0:1];
    reg [31:0] line_word [0:3];
    wire fetch = instruction_fetch && flash;
    wire spi_tick = half_count == HALF_DIV - 1;
    wire hit = fetch && line_valid[addr[3]] &&
               line_tag[addr[3]] == addr[23:4];
    wire [31:0] received_word = {rx[7:0], rx[15:8], rx[23:16], rx[31:24]};

    assign dq_out = state == CMD ? {3'b0, command[7]} :
                    state == ADDRESS ? address_shift[23:20] :
                    state == DATA ? (left[0] ? write_byte[3:0] : write_byte[7:4]) : 4'b0;
    assign ready = state == DONE || (state == IDLE && hit && initialized);
    assign read_data = fetch ? line_word[addr[3:2]] : received_word;

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            half_count <= 0;
            initialized <= 0;
            reset_enabled <= 0;
            left <= 0;
            lane <= 0;
            filling <= 0;
            line_valid <= 0;
            flash_cs_n <= 1;
            ram_cs_n <= 1;
            dq_oe <= 0;
            sck <= 0;
        end else case (state)
            IDLE: if (!initialized) begin
                if (power_ready) begin
                    ram_cs_n <= 0;
                    command <= reset_enabled ? 8'h99 : 8'h66;
                    dq_oe <= 4'h1;
                    left <= 8;
                    state <= CMD;
                end else dq_oe <= 4'hf;
            end else if (valid && !hit) begin
                filling <= fetch;
                flash_cs_n <= !flash;
                ram_cs_n <= flash;
                command <= writing ? 8'h38 : 8'heb;
                lane <= first_lane;
                address_shift <= fetch ? {addr[23:3], 3'b0} :
                                 {addr[23:2], writing ? first_lane : addr[1:0]};
                if (fetch) begin
                    line_valid[addr[3]] <= 0;
                    line_tag[addr[3]] <= addr[23:4];
                end
                dq_oe <= 4'h1;
                left <= 8;
                state <= CMD;
            end
            CMD, ADDRESS, DUMMY, DATA: begin
                if (spi_tick) begin
                    half_count <= 0;
                    sck <= !sck;
                    if (!sck) begin
                        // Sample before raising SCK, after half a cycle of settling.
                        if (state == DATA && !writing) rx <= {rx[27:0], dq_in};
                    end else begin
                        left <= left - 1'b1;
                        case (state)
                            CMD: command <= {command[6:0], 1'b0};
                            // After six address nibbles, Flash takes FFh mode bits.
                            ADDRESS: address_shift <= {address_shift[19:0], 4'hf};
                            DATA: begin
                                if (writing && left[0]) lane <= lane + 1'b1;
                                if (filling && left[2:0] == 3'd1) begin
                                    line_word[{addr[3], ~left[3]}] <= received_word;
                                    if (left == 1) line_valid[addr[3]] <= 1;
                                end
                            end
                            default: ;
                        endcase
                        if (left == 1) case (state)
                            CMD: if (!initialized) state <= STOP;
                            else begin
                                dq_oe <= 4'hf;
                                left <= flash ? 8 : 6;
                                state <= ADDRESS;
                            end
                            ADDRESS: begin
                                if (writing) begin
                                    left <= write_nibbles;
                                    state <= DATA;
                                end else begin
                                    dq_oe <= 0;
                                    left <= flash ? 4 : 6;
                                    state <= DUMMY;
                                end
                            end
                            DUMMY: begin
                                left <= filling ? 6'd16 : 6'd8;
                                state <= DATA;
                            end
                            DATA: state <= STOP;
                            default: state <= IDLE;
                        endcase
                    end
                end else begin
                    half_count <= half_count + 1'b1;
                end
            end
            STOP: begin
                flash_cs_n <= 1;
                ram_cs_n <= 1;
                dq_oe <= 0;
                if (!initialized) begin
                    if (reset_enabled) initialized <= 1;
                    reset_enabled <= 1;
                    state <= IDLE;
                end else state <= DONE;
            end
            DONE: state <= IDLE;
            default: state <= IDLE;
        endcase
    end
endmodule
