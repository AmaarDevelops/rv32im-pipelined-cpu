`timescale 1ns/1ps

// ============================================================================
// Module: dmem
// Data memory (RAM), 64 words x 32 bits
// Combinational read, synchronous write
// ============================================================================

module dmem (
    input  logic        clk,
    input  logic        we,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    output logic [31:0] rdata
);

    logic [31:0] mem [0:63];

    // Combinational read
    assign rdata = mem[addr[7:2]];

    // Synchronous write
    always_ff @(posedge clk) begin
        if (we)
            mem[addr[7:2]] <= wdata;
    end

endmodule
