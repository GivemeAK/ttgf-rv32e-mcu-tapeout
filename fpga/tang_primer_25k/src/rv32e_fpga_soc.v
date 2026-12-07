`default_nettype none

module rv32e_fpga_soc #(
    parameter integer CLK_HZ = 50_000_000,
    parameter integer BAUD = 115_200
) (
    input wire clk,
    input wire rst_n,
    input wire uart_in,
    input wire [7:0] gpio_in,
    output wire [7:0] gpio_out,
    output wire uart_out,
    output wire halted,
    output wire [2:0] fault,
    output wire [31:0] debug_pc,
    output wire [31:0] debug_instruction,
    output wire [31:0] debug_memory_address,
    output wire [2:0] debug_state,
    output wire memory_initialized
);
    wire flash_cs_n;
    wire ram_cs_n;
    wire mem_sck;
    wire [3:0] dq_out;
    wire [3:0] dq_in;
    wire [3:0] dq_oe;
    wire psram_ready;
    wire qspi_protocol_error;
    wire [2:0] qspi_fault_mode = 3'b000;

    rv32e_mcu #(
        .CLK_HZ(CLK_HZ),
        .BAUD(BAUD)
    ) mcu (
        .clk(clk),
        .rst_n(rst_n),
        .uart_in(uart_in),
        .debug_halt_request(1'b0),
        .gpio_in(gpio_in),
        .gpio_out(gpio_out),
        .uart_out(uart_out),
        .flash_cs_n(flash_cs_n),
        .ram_cs_n(ram_cs_n),
        .mem_sck(mem_sck),
        .dq_in(dq_in),
        .dq_out(dq_out),
        .dq_oe(dq_oe),
        .halted(halted),
        .fault(fault),
        .debug_pc(debug_pc),
        .debug_instruction(debug_instruction),
        .debug_memory_address(debug_memory_address),
        .debug_state(debug_state),
        .memory_initialized(memory_initialized)
    );

    qspi_slave_model qspi_model (
        .clk(clk),
        .rst_n(rst_n),
        .flash_cs_n(flash_cs_n),
        .ram_cs_n(ram_cs_n),
        .sck(mem_sck),
        .fault_mode(qspi_fault_mode),
        .dq_from_master(dq_out),
        .dq_to_master(dq_in),
        .psram_ready(psram_ready),
        .protocol_error(qspi_protocol_error)
    );

    wire unused = &{1'b0, dq_oe, psram_ready, qspi_protocol_error};
endmodule

`default_nettype wire
