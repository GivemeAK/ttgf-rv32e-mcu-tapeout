`default_nettype none

// W25Q128JV 6B (1-1-4), APS6404L EB/38 (1-4-4, SPI command mode).
module qspi_memory (
    input wire clk, rst_n, valid, flash, power_ready,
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
               DATA=3'd4, STOP=3'd5, NEXT_BYTE=3'd6, DONE=3'd7;
    reg [2:0] state;
    reg reset_enabled;
    reg [4:0] left;
    reg [7:0] command;
    reg [23:0] address_shift, transaction_address;
    reg [31:0] rx;
    reg [7:0] tx;
    reg [3:0] pending;
    reg [1:0] lane;
    wire [23:0] byte_address = addr + {22'b0, lane};
    wire [7:0] write_byte = write_data[{lane, 3'b0} +: 8];
    wire writing = write_mask != 0;

    assign dq_out = state == CMD ? {3'b0, command[7]} :
                    state == ADDRESS ? (flash ? {3'b0, address_shift[23]} : address_shift[23:20]) :
                    state == DATA ? tx[7:4] : 4'b0;
    assign ready = state == DONE;
    assign read_data = {rx[7:0], rx[15:8], rx[23:16], rx[31:24]};

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            initialized <= 0;
            reset_enabled <= 0;
            left <= 0;
            lane <= 0;
            pending <= 0;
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
            end else if (valid) begin
                if (writing) begin
                    lane <= 0;
                    pending <= write_mask;
                    state <= NEXT_BYTE;
                end else begin
                    flash_cs_n <= !flash;
                    ram_cs_n <= flash;
                    command <= flash ? 8'h6b : 8'heb;
                    transaction_address <= addr;
                    dq_oe <= 4'h1;
                    left <= 8;
                    state <= CMD;
                end
            end
            NEXT_BYTE: begin
                if (pending == 0) state <= DONE;
                else begin
                    pending[lane] <= 0;
                    lane <= lane + 1'b1;
                    if (pending[lane]) begin
                        ram_cs_n <= 0;
                        command <= 8'h38;
                        transaction_address <= byte_address;
                        tx <= write_byte;
                        dq_oe <= 4'h1;
                        left <= 8;
                        state <= CMD;
                    end
                end
            end
            CMD, ADDRESS, DUMMY, DATA: begin
                sck <= !sck;
                if (!sck) begin
                    // Sample before raising SCK, after half a cycle of settling.
                    if (state == DATA && !writing) rx <= {rx[27:0], dq_in};
                end else begin
                    left <= left - 1'b1;
                    case (state)
                        CMD: command <= {command[6:0], 1'b0};
                        ADDRESS: address_shift <= flash ? {address_shift[22:0], 1'b0} :
                                                          {address_shift[19:0], 4'b0};
                        DATA: tx <= {tx[3:0], 4'b0};
                        default: ;
                    endcase
                    if (left == 1) case (state)
                        CMD: if (!initialized) state <= STOP;
                        else begin
                            address_shift <= transaction_address;
                            dq_oe <= flash ? 4'h1 : 4'hf;
                            left <= flash ? 24 : 6;
                            state <= ADDRESS;
                        end
                        ADDRESS: begin
                            if (writing) begin
                                left <= 2;
                                state <= DATA;
                            end else begin
                                dq_oe <= 0;
                                left <= flash ? 8 : 6;
                                state <= DUMMY;
                            end
                        end
                        DUMMY: begin
                            left <= 8;
                            state <= DATA;
                        end
                        DATA: state <= STOP;
                        default: state <= IDLE;
                    endcase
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
                end else state <= writing ? NEXT_BYTE : DONE;
            end
            DONE: state <= IDLE;
            default: state <= IDLE;
        endcase
    end
endmodule
