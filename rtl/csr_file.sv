`timescale 1ns/1ps

// ============================================================================
// Module: csr_file
// CSR file + 64-bit mcycle + trap CSRs (mtvec, mepc, mcause, mstatus, mtval)
// ============================================================================

module csr_file (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [11:0] csr_addr,
    input  logic        csr_we,
    input  logic [31:0] csr_wdata,
    output logic [31:0] csr_rdata,
    input  logic        trap_enter,
    input  logic [31:0] trap_pc,
    input  logic [31:0] trap_cause,
    input  logic        trap_mret,
    output logic [31:0] mtvec_out,
    output logic [31:0] mepc_out
);

    logic [63:0] mcycle;
    logic [63:0] mcycle_next;
    logic [31:0] mcycle_lo, mcycle_hi;
    assign mcycle_lo = mcycle[31:0];
    assign mcycle_hi = mcycle[63:32];

    logic [31:0] mtvec, mepc, mcause, mtval;
    logic [31:0] mstatus;
    logic        mstatus_mie, mstatus_mpie;
    assign mstatus_mie  = mstatus[3];
    assign mstatus_mpie = mstatus[7];

    assign mtvec_out = mtvec;
    assign mepc_out  = mepc;

    // CSR read
    always_comb begin
        case (csr_addr)
            12'hB00: csr_rdata = mcycle_lo;
            12'hB80: csr_rdata = mcycle_hi;
            12'hC00: csr_rdata = mcycle_lo;
            12'hC80: csr_rdata = mcycle_hi;
            12'h301: csr_rdata = 32'h40001100;  // misa: RV32IM
            12'hF14: csr_rdata = 32'd0;         // mhartid
            12'h300: csr_rdata = mstatus;
            12'h305: csr_rdata = mtvec;
            12'h341: csr_rdata = mepc;
            12'h342: csr_rdata = mcause;
            12'h343: csr_rdata = mtval;
            default: csr_rdata = 32'd0;
        endcase
    end

    // mcycle next (write overrides increment on that cycle)
    always_comb begin
        mcycle_next = mcycle + 64'd1;
        if (csr_we && csr_addr == 12'hB00)
            mcycle_next = {mcycle_hi, csr_wdata};
        else if (csr_we && csr_addr == 12'hB80)
            mcycle_next = {csr_wdata, mcycle_lo};
    end

    // mstatus next (whole-word ops only, no bit-selects)
    // bit 3 = MIE, bit 7 = MPIE, bits 12:11 = MPP
    logic [31:0] mstatus_next;
    always_comb begin
        mstatus_next = mstatus;
        if (trap_enter) begin
            // MPIE <= MIE, MIE <= 0, MPP <= 3
            mstatus_next = (mstatus & ~32'h00001888)
                         | (mstatus_mie ? 32'h00000080 : 32'd0)
                         | 32'h00001800;
        end else if (trap_mret) begin
            // MIE <= MPIE, MPIE <= 1, MPP <= 0
            mstatus_next = (mstatus & ~32'h00001888)
                         | (mstatus_mpie ? 32'h00000008 : 32'd0)
                         | 32'h00000080;
        end else if (csr_we && csr_addr == 12'h300) begin
            mstatus_next = csr_wdata;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mcycle  <= 64'd0;
            mtvec   <= 32'd0;
            mepc    <= 32'd0;
            mcause  <= 32'd0;
            mtval   <= 32'd0;
            mstatus <= 32'd0;
        end else begin
            mcycle  <= mcycle_next;
            mstatus <= mstatus_next;

            if (trap_enter) begin
                mepc   <= trap_pc & 32'hFFFFFFFC;
                mcause <= trap_cause;
                mtval  <= 32'd0;
            end else if (csr_we) begin
                case (csr_addr)
                    12'h305: mtvec  <= csr_wdata & 32'hFFFFFFFC;
                    12'h341: mepc   <= csr_wdata & 32'hFFFFFFFC;
                    12'h342: mcause <= csr_wdata;
                    12'h343: mtval  <= csr_wdata;
                    default: ;
                endcase
            end
        end
    end

endmodule
