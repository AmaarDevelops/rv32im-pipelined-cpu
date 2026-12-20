`timescale 1ns/1ps

// ============================================================================
// Module: cpu
// RV32I single-cycle CPU
// Datapath: PC -> imem -> decoder -> regfile + ALU + dmem -> wb -> PC
// ============================================================================

module cpu (
    input  logic        clk,
    input  logic        rst_n,
    output logic [31:0] pc_out,
    output logic        halt
);

    // ---------------- PC ----------------
    logic [31:0] pc, pc_next, pc_plus_4;
    assign pc_out    = pc;
    assign pc_plus_4 = pc + 32'd4;

    // ---------------- Instruction fetch ----------------
    logic [31:0] instr;

    imem u_imem (
        .addr  (pc),
        .instr (instr)
    );

    // ---------------- Decoder ----------------
    logic [6:0]  opcode;
    logic [4:0]  rd, rs1, rs2;
    logic [2:0]  funct3;
    logic [31:0] imm;
    logic [3:0]  alu_op;
    logic [1:0]  alu_a_sel;
    logic        alu_b_sel;
    logic        reg_write, mem_read, mem_write, mem_to_reg;
    logic        branch, jump, is_jalr, branch_take_on_zero;

    decoder u_dec (
        .instr              (instr),
        .opcode             (opcode),
        .rd                 (rd),
        .rs1                (rs1),
        .rs2                (rs2),
        .funct3             (funct3),
        .imm                (imm),
        .alu_op             (alu_op),
        .alu_a_sel          (alu_a_sel),
        .alu_b_sel          (alu_b_sel),
        .reg_write          (reg_write),
        .mem_read           (mem_read),
        .mem_write          (mem_write),
        .mem_to_reg         (mem_to_reg),
        .branch             (branch),
        .jump               (jump),
        .is_jalr            (is_jalr),
        .branch_take_on_zero(branch_take_on_zero)
    );

    // ---------------- Register file ----------------
    logic [31:0] rs1_val, rs2_val, wb_data;

    regfile u_rf (
        .clk    (clk),
        .we     (reg_write),
        .waddr  (rd),
        .wdata  (wb_data),
        .raddr1 (rs1),
        .rdata1 (rs1_val),
        .raddr2 (rs2),
        .rdata2 (rs2_val)
    );

    // ---------------- ALU ----------------
    logic [31:0] alu_a, alu_b, alu_result;
    logic        alu_zero;

    always_comb begin
        case (alu_a_sel)
            2'd0:    alu_a = rs1_val;
            2'd1:    alu_a = pc;
            2'd2:    alu_a = 32'd0;
            default: alu_a = 32'd0;
        endcase
        alu_b = alu_b_sel ? imm : rs2_val;
    end

    alu u_alu (
        .a      (alu_a),
        .b      (alu_b),
        .op     (alu_op),
        .result (alu_result),
        .zero   (alu_zero)
    );

    // ---------------- Data memory ----------------
    logic [31:0] dmem_rdata;

    dmem u_dmem (
        .clk   (clk),
        .we    (mem_write),
        .addr  (alu_result),
        .wdata (rs2_val),
        .rdata (dmem_rdata)
    );

    // ---------------- Writeback mux ----------------
    always_comb begin
        if (jump)
            wb_data = pc_plus_4;
        else if (mem_to_reg)
            wb_data = dmem_rdata;
        else
            wb_data = alu_result;
    end

    // ---------------- Branch / jump / next PC ----------------
    logic        branch_taken;
    logic [31:0] branch_target, jump_target;

    assign branch_taken  = branch && (alu_zero == branch_take_on_zero);
    assign branch_target = pc + imm;
    assign jump_target   = is_jalr ? (alu_result & ~32'd1) : alu_result;

    always_comb begin
        if (branch_taken)
            pc_next = branch_target;
        else if (jump)
            pc_next = jump_target;
        else
            pc_next = pc_plus_4;
    end

    // ---------------- Halt detection ----------------
    // Any jump that targets itself = infinite loop = halted
    assign halt = (pc_next == pc);

    // ---------------- PC register ----------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            pc <= 32'd0;
        else
            pc <= pc_next;
    end

endmodule
