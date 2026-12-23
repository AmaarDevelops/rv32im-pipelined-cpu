`timescale 1ns/1ps

// ============================================================================
// Module: regfile
// RV32I 32 x 32-bit register file
// ============================================================================

module regfile (
    input  logic        clk,
    input  logic        we,
    input  logic [4:0]  waddr,
    input  logic [31:0] wdata,
    input  logic [4:0]  raddr1,
    output logic [31:0] rdata1,
    input  logic [4:0]  raddr2,
    output logic [31:0] rdata2
);

    logic [31:0] regs [1:31];

    // Debug aliases so Icarus dumps register values into the VCD
    wire [31:0] dbg_x1 = regs[1];
    wire [31:0] dbg_x2 = regs[2];
    wire [31:0] dbg_x3 = regs[3];
    wire [31:0] dbg_x4 = regs[4];
    wire [31:0] dbg_x5 = regs[5];
    wire [31:0] dbg_x6 = regs[6];

    assign rdata1 = (raddr1 == 5'd0) ? 32'd0 : regs[raddr1];
    assign rdata2 = (raddr2 == 5'd0) ? 32'd0 : regs[raddr2];

    always_ff @(posedge clk) begin
        if (we && waddr != 5'd0)
            regs[waddr] <= wdata;
    end

endmodule
