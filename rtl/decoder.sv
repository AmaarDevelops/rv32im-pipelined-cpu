`timescale 1ns/1ps

// ============================================================================
// Module: decoder
// RV32I + RV32M + Zicsr + trap instruction decoder
// ============================================================================

module decoder (
    input  logic [31:0] instr,

    output logic [6:0]  opcode,
    output logic [4:0]  rd,
    output logic [4:0]  rs1,
    output logic [4:0]  rs2,
    output logic [2:0]  funct3,

    output logic [31:0] imm,

    output logic [3:0]  alu_op,
    output logic [1:0]  alu_a_sel,
    output logic        alu_b_sel,
    output logic        is_m,
    output logic        is_csr,
    output logic [11:0] csr_addr,
    output logic        is_ecall,
    output logic        is_ebreak,
    output logic        is_mret,

    output logic        reg_write,

    output logic        mem_read,
    output logic        mem_write,
    output logic        mem_to_reg,

    output logic        branch,
    output logic        jump,
    output logic        is_jalr,
    output logic        branch_take_on_zero
);

    localparam logic [6:0]
        OPC_LUI    = 7'b0110111,
        OPC_AUIPC  = 7'b0010111,
        OPC_JAL    = 7'b1101111,
        OPC_JALR   = 7'b1100111,
        OPC_BRANCH = 7'b1100011,
        OPC_LOAD   = 7'b0000011,
        OPC_STORE  = 7'b0100011,
        OPC_IMM    = 7'b0010011,
        OPC_REG    = 7'b0110011,
        OPC_SYSTEM = 7'b1110011;

    localparam logic [3:0]
        ALU_ADD  = 4'b0000,
        ALU_SUB  = 4'b0001,
        ALU_AND  = 4'b0010,
        ALU_OR   = 4'b0011,
        ALU_XOR  = 4'b0100,
        ALU_SLL  = 4'b0101,
        ALU_SRL  = 4'b0110,
        ALU_SRA  = 4'b0111,
        ALU_SLT  = 4'b1000,
        ALU_SLTU = 4'b1001;

    assign opcode = instr[6:0];
    assign rd     = instr[11:7];
    assign funct3 = instr[14:12];
    assign rs1    = instr[19:15];
    assign rs2    = instr[24:20];

    logic        bit30;
    logic [6:0]  funct7;
    logic [11:0] csr_addr_field;
    assign bit30          = instr[30];
    assign funct7         = instr[31:25];
    assign csr_addr_field = instr[31:20];

    logic [31:0] imm_i, imm_s, imm_b, imm_u, imm_j;
    assign imm_i = {{20{instr[31]}}, instr[31:20]};
    assign imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};
    assign imm_b = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
    assign imm_u = {instr[31:12], 12'b0};
    assign imm_j = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};

    always_comb begin
        imm                 = 32'd0;
        alu_op              = ALU_ADD;
        alu_a_sel           = 2'd0;
        alu_b_sel           = 1'b0;
        is_m                = 1'b0;
        is_csr              = 1'b0;
        csr_addr            = 12'd0;
        is_ecall            = 1'b0;
        is_ebreak           = 1'b0;
        is_mret             = 1'b0;
        reg_write           = 1'b0;
        mem_read            = 1'b0;
        mem_write           = 1'b0;
        mem_to_reg          = 1'b0;
        branch              = 1'b0;
        jump                = 1'b0;
        is_jalr             = 1'b0;
        branch_take_on_zero = 1'b0;

        case (opcode)
            OPC_LUI: begin
                imm = imm_u; alu_op = ALU_ADD; alu_a_sel = 2'd2;
                alu_b_sel = 1'b1; reg_write = 1'b1;
            end

            OPC_AUIPC: begin
                imm = imm_u; alu_op = ALU_ADD; alu_a_sel = 2'd1;
                alu_b_sel = 1'b1; reg_write = 1'b1;
            end

            OPC_JAL: begin
                imm = imm_j; alu_op = ALU_ADD; alu_a_sel = 2'd1;
                alu_b_sel = 1'b1; reg_write = 1'b1;
                jump = 1'b1; is_jalr = 1'b0;
            end

            OPC_JALR: begin
                imm = imm_i; alu_op = ALU_ADD; alu_a_sel = 2'd0;
                alu_b_sel = 1'b1; reg_write = 1'b1;
                jump = 1'b1; is_jalr = 1'b1;
            end

            OPC_BRANCH: begin
                imm = imm_b; branch = 1'b1;
                alu_a_sel = 2'd0; alu_b_sel = 1'b0;
                case (funct3)
                    3'b000: begin alu_op = ALU_SUB;  branch_take_on_zero = 1'b1; end
                    3'b001: begin alu_op = ALU_SUB;  branch_take_on_zero = 1'b0; end
                    3'b100: begin alu_op = ALU_SLT;  branch_take_on_zero = 1'b0; end
                    3'b101: begin alu_op = ALU_SLT;  branch_take_on_zero = 1'b1; end
                    3'b110: begin alu_op = ALU_SLTU; branch_take_on_zero = 1'b0; end
                    3'b111: begin alu_op = ALU_SLTU; branch_take_on_zero = 1'b1; end
                    default: begin alu_op = ALU_ADD; branch_take_on_zero = 1'b0; end
                endcase
            end

            OPC_LOAD: begin
                imm = imm_i; alu_op = ALU_ADD; alu_a_sel = 2'd0;
                alu_b_sel = 1'b1; reg_write = 1'b1;
                mem_read = 1'b1; mem_to_reg = 1'b1;
            end

            OPC_STORE: begin
                imm = imm_s; alu_op = ALU_ADD; alu_a_sel = 2'd0;
                alu_b_sel = 1'b1; mem_write = 1'b1;
            end

            OPC_IMM: begin
                imm = imm_i; alu_a_sel = 2'd0; alu_b_sel = 1'b1; reg_write = 1'b1;
                case (funct3)
                    3'b000: alu_op = ALU_ADD;
                    3'b001: alu_op = ALU_SLL;
                    3'b010: alu_op = ALU_SLT;
                    3'b011: alu_op = ALU_SLTU;
                    3'b100: alu_op = ALU_XOR;
                    3'b101: alu_op = bit30 ? ALU_SRA : ALU_SRL;
                    3'b110: alu_op = ALU_OR;
                    3'b111: alu_op = ALU_AND;
                    default: alu_op = ALU_ADD;
                endcase
            end

            OPC_REG: begin
                alu_a_sel = 2'd0;
                alu_b_sel = 1'b0;
                reg_write = 1'b1;
                if (funct7 == 7'b0000001) begin
                    is_m  = 1'b1;
                    alu_op = ALU_ADD;
                end else begin
                    case (funct3)
                        3'b000: alu_op = bit30 ? ALU_SUB : ALU_ADD;
                        3'b001: alu_op = ALU_SLL;
                        3'b010: alu_op = ALU_SLT;
                        3'b011: alu_op = ALU_SLTU;
                        3'b100: alu_op = ALU_XOR;
                        3'b101: alu_op = bit30 ? ALU_SRA : ALU_SRL;
                        3'b110: alu_op = ALU_OR;
                        3'b111: alu_op = ALU_AND;
                        default: alu_op = ALU_ADD;
                    endcase
                end
            end

            OPC_SYSTEM: begin
                case (funct3)
                    3'b001, 3'b010, 3'b011,
                    3'b101, 3'b110, 3'b111: begin
                        is_csr    = 1'b1;
                        csr_addr  = csr_addr_field;
                        reg_write = 1'b1;
                    end
                    3'b000: begin
                        if (csr_addr_field == 12'h000)
                            is_ecall = 1'b1;
                        else if (csr_addr_field == 12'h001)
                            is_ebreak = 1'b1;
                        else if (csr_addr_field == 12'h302)
                            is_mret = 1'b1;
                    end
                    default: ;
                endcase
            end

            default: begin
            end
        endcase
    end

endmodule
