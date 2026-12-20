`timescale 1ns/1ps

module tb_decoder;
    logic [31:0] instr;
    logic [6:0]  opcode;
    logic [4:0]  rd, rs1, rs2;
    logic [2:0]  funct3;
    logic [31:0] imm;
    logic [3:0]  alu_op;
    logic [1:0]  alu_a_sel;
    logic        alu_b_sel;
    logic        is_m;
    logic        reg_write, mem_read, mem_write, mem_to_reg;
    logic        branch, jump, is_jalr, branch_take_on_zero;

    decoder u_dut (
        .instr(instr),
        .opcode(opcode), .rd(rd), .rs1(rs1), .rs2(rs2), .funct3(funct3),
        .imm(imm),
        .alu_op(alu_op), .alu_a_sel(alu_a_sel), .alu_b_sel(alu_b_sel),
        .is_m(is_m),
        .reg_write(reg_write), .mem_read(mem_read), .mem_write(mem_write),
        .mem_to_reg(mem_to_reg),
        .branch(branch), .jump(jump), .is_jalr(is_jalr),
        .branch_take_on_zero(branch_take_on_zero)
    );

    localparam logic [3:0]
        ALU_ADD=4'b0000, ALU_SUB=4'b0001, ALU_AND=4'b0010, ALU_OR=4'b0011,
        ALU_XOR=4'b0100, ALU_SLL=4'b0101, ALU_SRL=4'b0110, ALU_SRA=4'b0111,
        ALU_SLT=4'b1000, ALU_SLTU=4'b1001;

    // 6 remaining flags: mem_rd, mem_wr, mem_to_reg, branch, jump, is_jalr
    `define QUIET_CTRL 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0

    task automatic check(
        input logic [31:0] exp_imm,
        input logic [3:0]  exp_alu_op,
        input logic [1:0]  exp_a_sel,
        input logic        exp_b_sel,
        input logic        exp_reg_we,
        input logic        exp_mem_rd,
        input logic        exp_mem_wr,
        input logic        exp_mem_to_reg,
        input logic        exp_branch,
        input logic        exp_jump,
        input logic        exp_is_jalr,
        input string       name
    );
        if (imm !== exp_imm)
            $display("FAIL %s: imm=%h exp=%h", name, imm, exp_imm);
        if (alu_op !== exp_alu_op)
            $display("FAIL %s: alu_op=%0d exp=%0d", name, alu_op, exp_alu_op);
        if (alu_a_sel !== exp_a_sel)
            $display("FAIL %s: alu_a_sel=%0d exp=%0d", name, alu_a_sel, exp_a_sel);
        if (alu_b_sel !== exp_b_sel)
            $display("FAIL %s: alu_b_sel=%b exp=%b", name, alu_b_sel, exp_b_sel);
        if (reg_write !== exp_reg_we)
            $display("FAIL %s: reg_write=%b exp=%b", name, reg_write, exp_reg_we);
        if (mem_read !== exp_mem_rd)
            $display("FAIL %s: mem_read=%b exp=%b", name, mem_read, exp_mem_rd);
        if (mem_write !== exp_mem_wr)
            $display("FAIL %s: mem_write=%b exp=%b", name, mem_write, exp_mem_wr);
        if (mem_to_reg !== exp_mem_to_reg)
            $display("FAIL %s: mem_to_reg=%b exp=%b", name, mem_to_reg, exp_mem_to_reg);
        if (branch !== exp_branch)
            $display("FAIL %s: branch=%b exp=%b", name, branch, exp_branch);
        if (jump !== exp_jump)
            $display("FAIL %s: jump=%b exp=%b", name, jump, exp_jump);
        if (is_jalr !== exp_is_jalr)
            $display("FAIL %s: is_jalr=%b exp=%b", name, is_jalr, exp_is_jalr);
        $display("CHECKED %s", name);
    endtask

    task automatic check_m(input logic exp_is_m, input string name);
        if (is_m !== exp_is_m)
            $display("FAIL %s: is_m=%b exp=%b", name, is_m, exp_is_m);
        else
            $display("PASS %s: is_m=%b", name, is_m);
    endtask

    initial begin
        // R-type ALU
        instr = 32'h003100B3; #1;  check(32'd0, ALU_ADD, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "add x1,x2,x3");
        check_m(1'b0, "add");
        instr = 32'h403100B3; #1;  check(32'd0, ALU_SUB, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "sub x1,x2,x3");
        instr = 32'h003170B3; #1;  check(32'd0, ALU_AND, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "and x1,x2,x3");
        instr = 32'h003160B3; #1;  check(32'd0, ALU_OR,  2'd0, 1'b0, 1'b1, `QUIET_CTRL, "or x1,x2,x3");
        instr = 32'h003140B3; #1;  check(32'd0, ALU_XOR, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "xor x1,x2,x3");
        instr = 32'h003110B3; #1;  check(32'd0, ALU_SLL, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "sll x1,x2,x3");
        instr = 32'h003150B3; #1;  check(32'd0, ALU_SRL, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "srl x1,x2,x3");
        instr = 32'h403150B3; #1;  check(32'd0, ALU_SRA, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "sra x1,x2,x3");
        instr = 32'h003120B3; #1;  check(32'd0, ALU_SLT, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "slt x1,x2,x3");
        instr = 32'h003130B3; #1;  check(32'd0, ALU_SLTU, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "sltu x1,x2,x3");

        // I-type ALU
        instr = 32'h00510093; #1;  check(32'd5, ALU_ADD, 2'd0, 1'b1, 1'b1, `QUIET_CTRL, "addi x1,x2,5");
        instr = 32'h00411093; #1;  check(32'd4, ALU_SLL, 2'd0, 1'b1, 1'b1, `QUIET_CTRL, "slli x1,x2,4");
        instr = 32'h00415093; #1;  check(32'd4, ALU_SRL, 2'd0, 1'b1, 1'b1, `QUIET_CTRL, "srli x1,x2,4");
        instr = 32'h40415093; #1;  check(32'h00000404, ALU_SRA, 2'd0, 1'b1, 1'b1, `QUIET_CTRL, "srai x1,x2,4");
        instr = 32'h7FF17093; #1;  check(32'd2047, ALU_AND, 2'd0, 1'b1, 1'b1, `QUIET_CTRL, "andi x1,x2,0x7FF");

        // U-type
        instr = 32'h123450B7; #1;  check(32'h12345000, ALU_ADD, 2'd2, 1'b1, 1'b1, `QUIET_CTRL, "lui x1,0x12345");
        instr = 32'h12345097; #1;  check(32'h12345000, ALU_ADD, 2'd1, 1'b1, 1'b1, `QUIET_CTRL, "auipc x1,0x12345");

        // Load
        instr = 32'h01012083; #1;  check(32'd16, ALU_ADD, 2'd0, 1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, "lw x1,16(x2)");

        // Store
        instr = 32'h00112423; #1;  check(32'd8, ALU_ADD, 2'd0, 1'b1, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, "sw x1,8(x2)");

        // Branches
        instr = 32'h00208463; #1;  check(32'd8, ALU_SUB, 2'd0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0, "beq x1,x2,8");
        instr = 32'h00209463; #1;  check(32'd8, ALU_SUB, 2'd0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0, "bne x1,x2,8");
        instr = 32'h0020C463; #1;  check(32'd8, ALU_SLT, 2'd0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0, "blt x1,x2,8");
        instr = 32'h0020D463; #1;  check(32'd8, ALU_SLT, 2'd0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0, "bge x1,x2,8");
        instr = 32'h0020E463; #1;  check(32'd8, ALU_SLTU, 2'd0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0, "bltu x1,x2,8");
        instr = 32'h0020F463; #1;  check(32'd8, ALU_SLTU, 2'd0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0, "bgeu x1,x2,8");

        // Jumps
        instr = 32'h008000EF; #1;  check(32'd8, ALU_ADD, 2'd1, 1'b1, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b0, "jal x1,8");
        instr = 32'h010100E7; #1;  check(32'd16, ALU_ADD, 2'd0, 1'b1, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b1, "jalr x1,16(x2)");

        // RV32M instructions (opcode 0x33, funct7=0000001)
        instr = 32'h023100B3; #1;  // mul x1,x2,x3
        check(32'd0, ALU_ADD, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "mul x1,x2,x3");
        check_m(1'b1, "mul");

        instr = 32'h023140B3; #1;  // div x1,x2,x3 (funct3=100)
        check(32'd0, ALU_ADD, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "div x1,x2,x3");
        check_m(1'b1, "div");

        instr = 32'h023160B3; #1;  // rem x1,x2,x3 (funct3=110)
        check(32'd0, ALU_ADD, 2'd0, 1'b0, 1'b1, `QUIET_CTRL, "rem x1,x2,x3");
        check_m(1'b1, "rem");

        $display("Decoder tests complete.");
        $finish;
    end
endmodule
