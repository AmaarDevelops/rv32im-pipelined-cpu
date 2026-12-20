`timescale 1ns/1ps

// ============================================================================
// Module: csr_file
// Minimal CSR file + 64-bit mcycle counter
// Supported CSRs:
//   0xB00 mcycle  (rw, low 32)      0xB80 mcycleh (rw, high 32)
//   0xC00 cycle   (ro, low 32)      0xC80 cycleh  (ro, high 32)
//   0x301 misa    (ro, RV32IM)      0xF14 mhartid (ro, 0)
// ============================================================================

module csr_file (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [11:0] csr_addr,
    input  logic        csr_we,
    input  logic [31:0] csr_wdata,
    output logic [31:0] csr_rdata
);

    logic [63:0] mcycle;
    logic [63:0] mcycle_next;

    // Extract halves outside always_comb (Icarus constant-select workaround)
    logic [31:0] mcycle_lo, mcycle_hi;
    assign mcycle_lo = mcycle[31:0];
    assign mcycle_hi = mcycle[63:32];

    always_comb begin
        case (csr_addr)
            12'hB00: csr_rdata = mcycle_lo;
            12'hB80: csr_rdata = mcycle_hi;
            12'hC00: csr_rdata = mcycle_lo;
            12'hC80: csr_rdata = mcycle_hi;
            12'h301: csr_rdata = 32'h40001100;
            12'hF14: csr_rdata = 32'd0;
            default: csr_rdata = 32'd0;
        endcase
    end

    always_comb begin
        mcycle_next = mcycle + 64'd1;
        if (csr_we && csr_addr == 12'hB00)
            mcycle_next = {mcycle_hi, csr_wdata};
        else if (csr_we && csr_addr == 12'hB80)
            mcycle_next = {csr_wdata, mcycle_lo};
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) mcycle <= 64'd0;
        else        mcycle <= mcycle_next;
    end

endmodule
