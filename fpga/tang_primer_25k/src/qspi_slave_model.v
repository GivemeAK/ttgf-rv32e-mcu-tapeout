`default_nettype none

// Synthesisable W25Q128/APS6404-lite model for the Tang Primer validation.
// It supports only the commands used by src/qspi_memory.v:
//   66h/99h PSRAM reset, EBh 1-4-4 read, 38h 1-4-4 PSRAM write.
module qspi_slave_model (
    input wire clk,
    input wire rst_n,
    input wire flash_cs_n,
    input wire ram_cs_n,
    input wire sck,
    input wire [2:0] fault_mode,
    input wire [3:0] dq_from_master,
    output reg [3:0] dq_to_master,
    output reg psram_ready,
    output reg protocol_error
);
    localparam [7:0] CMD_RESET_ENABLE = 8'h66;
    localparam [7:0] CMD_RESET = 8'h99;
    localparam [7:0] CMD_FAST_READ = 8'hEB;
    localparam [7:0] CMD_PAGE_PROGRAM = 8'h38;

    localparam integer RAM_WORD_BITS = 14;
    localparam integer RAM_WORDS = 1 << RAM_WORD_BITS;

    wire selected = !flash_cs_n || !ram_cs_n;
    wire [5:0] read_edge = edge_count - 6'd20;
    wire [5:0] response_edges = selected_flash ? 6'd16 : 6'd8;
    wire read_response_active =
        command == CMD_FAST_READ &&
        edge_count >= 6'd20 &&
        edge_count < (6'd20 + response_edges);
    wire [4:0] response_byte_index = read_edge[5:1];
    wire response_low_nibble = read_edge[0];

    reg selected_previous;
    reg selected_flash;
    reg [5:0] edge_count;
    reg [7:0] command;
    reg [23:0] address;

    // Flash image. address is a 32-bit word address.
    wire [15:0] flash_byte_address =
        address[15:0] + {11'b0, response_byte_index};
    wire [13:0] flash_word_address = flash_byte_address[15:2];
    wire [31:0] flash_word;
    reg [7:0] flash_byte;

    boot_rom flash_rom (
        .address(flash_word_address),
        .data(flash_word)
    );

    always @* begin
        if (fault_mode[0]) begin
            flash_byte = 8'hff;
        end else begin
            case (flash_byte_address[1:0])
                2'd0: flash_byte = flash_word[7:0];
                2'd1: flash_byte = flash_word[15:8];
                2'd2: flash_byte = flash_word[23:16];
                default: flash_byte = flash_word[31:24];
            endcase
        end
    end

    // 64 KiB PSRAM backing store with one synchronous read/write port.
    reg [31:0] ram [0:RAM_WORDS-1];
    reg [31:0] ram_read_data;
    reg ram_read_enable;
    reg [RAM_WORD_BITS-1:0] ram_read_address;
    reg ram_write_enable;
    reg [RAM_WORD_BITS-1:0] ram_write_address;
    reg [31:0] ram_write_data;

    always @(posedge clk) begin
        if (ram_write_enable)
            ram[ram_write_address] <= ram_write_data;
        if (ram_read_enable)
            ram_read_data <= ram[ram_read_address];
    end

    function [31:0] merge_write;
        input [31:0] original;
        input [31:0] replacement;
        input [3:0] write_mask;
        begin
            merge_write[31:24] =
                write_mask[3] ? replacement[31:24] : original[31:24];
            merge_write[23:16] =
                write_mask[2] ? replacement[23:16] : original[23:16];
            merge_write[15:8] =
                write_mask[1] ? replacement[15:8] : original[15:8];
            merge_write[7:0] =
                write_mask[0] ? replacement[7:0] : original[7:0];
        end
    endfunction

    reg write_high_valid;
    reg [3:0] write_high_nibble;
    reg [1:0] write_byte_count;
    reg [3:0] pending_write_mask;
    reg [31:0] pending_write_bytes;
    wire [31:0] effective_ram_read_data =
        fault_mode[2] ? 32'b0 : ram_read_data;
    wire [7:0] response_byte = selected_flash ? flash_byte :
                               effective_ram_read_data[
                                   ({address[1:0], 3'b0} +
                                    {response_byte_index[1:0], 3'b0}) +: 8];

    always @(posedge clk) begin
        ram_read_enable <= 1'b0;
        ram_write_enable <= 1'b0;

        if (!rst_n) begin
            selected_previous <= 1'b0;
            selected_flash <= 1'b0;
            edge_count <= 6'b0;
            command <= 8'b0;
            address <= 24'b0;
            dq_to_master <= 4'b0;
            psram_ready <= 1'b0;
            protocol_error <= 1'b0;
            write_high_valid <= 1'b0;
            write_high_nibble <= 4'b0;
            write_byte_count <= 2'b0;
            pending_write_mask <= 4'b0;
            pending_write_bytes <= 32'b0;
            ram_read_address <= {RAM_WORD_BITS{1'b0}};
            ram_write_address <= {RAM_WORD_BITS{1'b0}};
            ram_write_data <= 32'b0;
        end else begin
            selected_previous <= selected;

            if (!selected) begin
                dq_to_master <= 4'b0;

                if (selected_previous) begin
                    if (!selected_flash &&
                        command == CMD_PAGE_PROGRAM &&
                        !fault_mode[1]) begin
                        ram_write_address <= address[RAM_WORD_BITS+1:2];
                        ram_write_data <= merge_write(
                            ram_read_data, pending_write_bytes, pending_write_mask
                        );
                        ram_write_enable <= 1'b1;
                    end
                end
            end else if (!selected_previous) begin
                selected_flash <= !flash_cs_n;
                edge_count <= sck ? 6'b0 : 6'b1;
                // The CS-low and first SCK-rising events appear one system
                // clock later at this slave. Sample bit zero here.
                command <= sck ? 8'b0 : {7'b0, dq_from_master[0]};
                address <= 24'b0;
                dq_to_master <= 4'b0;
                write_high_valid <= 1'b0;
                write_byte_count <= 2'b0;
                pending_write_mask <= 4'b0;
                pending_write_bytes <= 32'b0;
            end else if (!sck) begin
                // qspi_memory raises SCK after sampling dq_in. This branch
                // therefore represents the upcoming SCK rising edge.
                if (edge_count < 6'd8) begin
                    command <= {command[6:0], dq_from_master[0]};
                end else if (edge_count < 6'd14 &&
                             (command == CMD_FAST_READ ||
                              command == CMD_PAGE_PROGRAM)) begin
                    address <= {address[19:0], dq_from_master};
                end

                if (edge_count == 6'd13 && !selected_flash) begin
                    ram_read_address <=
                        {address[RAM_WORD_BITS-3:0], dq_from_master[3:2]};
                    ram_read_enable <= 1'b1;
                end

                if (!selected_flash &&
                    command == CMD_PAGE_PROGRAM &&
                    edge_count >= 6'd14) begin
                    if (!write_high_valid) begin
                        write_high_nibble <= dq_from_master;
                        write_high_valid <= 1'b1;
                    end else begin
                        case (address[1:0] + write_byte_count)
                            2'd0: begin
                                pending_write_bytes[7:0] <=
                                    {write_high_nibble, dq_from_master};
                                pending_write_mask[0] <= 1'b1;
                            end
                            2'd1: begin
                                pending_write_bytes[15:8] <=
                                    {write_high_nibble, dq_from_master};
                                pending_write_mask[1] <= 1'b1;
                            end
                            2'd2: begin
                                pending_write_bytes[23:16] <=
                                    {write_high_nibble, dq_from_master};
                                pending_write_mask[2] <= 1'b1;
                            end
                            default: begin
                                pending_write_bytes[31:24] <=
                                    {write_high_nibble, dq_from_master};
                                pending_write_mask[3] <= 1'b1;
                            end
                        endcase
                        write_high_valid <= 1'b0;
                        write_byte_count <= write_byte_count + 1'b1;
                    end
                end

                if (edge_count == 6'd7) begin
                    if (selected_flash) begin
                        if ({command[6:0], dq_from_master[0]} != CMD_FAST_READ)
                            protocol_error <= 1'b1;
                    end else begin
                        case ({command[6:0], dq_from_master[0]})
                            CMD_RESET_ENABLE: ;
                            CMD_RESET: psram_ready <= 1'b1;
                            CMD_FAST_READ,
                            CMD_PAGE_PROGRAM:
                                if (!psram_ready)
                                    protocol_error <= 1'b1;
                            default: protocol_error <= 1'b1;
                        endcase
                    end
                end

                edge_count <= edge_count + 1'b1;
            end else if (read_response_active) begin
                dq_to_master <= response_low_nibble ?
                                response_byte[3:0] : response_byte[7:4];
            end else begin
                dq_to_master <= 4'b0;
            end
        end
    end
endmodule

`default_nettype wire
