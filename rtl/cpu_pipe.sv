`timescale 1ns/1ps

module cpu_pipe (
    input  logic        clk,
    input  logic        rst_n,
    output logic [31:0] pc_out,
    output logic        halt,
    output logic        uart_we,
    output logic [7:0]  uart_wdata,
    input  logic        uart_rx_valid,
    input  logic [7:0]  uart_rx_data,
    output logic        uart_rx_read
);

    // IF/ID
    logic [31:0] pc_if, instr_if;
    logic [31:0] pc_id, instr_id;
    logic        if_id_valid;

    // ID/EX
    logic [31:0] pc_ex, rs1_val_ex, rs2_val_ex, imm_ex;
    logic [4:0]  rs1_ex, rs2_ex, rd_ex;
    logic [2:0]  funct3_ex;
    logic        is_m_ex;
    logic        is_csr_ex;
    logic [11:0] csr_addr_ex;
    logic        is_ecall_ex, is_ebreak_ex, is_mret_ex;
    logic [3:0]  alu_op_ex;
    logic [1:0]  alu_a_sel_ex;
    logic        alu_b_sel_ex;
    logic        reg_write_ex, mem_read_ex, mem_write_ex, mem_to_reg_ex;
    logic        branch_ex, jump_ex, is_jalr_ex, branch_take_on_zero_ex;
    logic        id_ex_valid;

    // EX/MEM
    logic [31:0] alu_result_ex_mem, rs2_val_ex_mem, pc_plus4_ex;
    logic [4:0]  rd_ex_mem;
    logic        reg_write_ex_mem, mem_read_ex_mem, mem_write_ex_mem, mem_to_reg_ex_mem;
    logic        branch_ex_mem, jump_ex_mem, is_jalr_ex_mem;
    logic        alu_zero_ex;
    logic        branch_take_on_zero_ex_mem;
    logic        ex_mem_valid;

    // MEM/WB
    logic [31:0] alu_result_mem, dmem_rdata_mem, pc_plus4_mem;
    logic [4:0]  rd_mem;
    logic        reg_write_mem, mem_read_mem, mem_write_mem, mem_to_reg_mem;
    logic        branch_mem, jump_mem, is_jalr_mem;
    logic        mem_wb_valid;
    logic [31:0] wb_data;
    logic [4:0]  rd_wb;
    logic        reg_write_wb;

    // IF
    logic [31:0] instr;
    assign pc_out = pc_if;

    imem u_imem (
        .addr  (pc_if),
        .instr (instr)
    );

    // ID
    logic [6:0]  opcode_id;
    logic [4:0]  rd_dec, rs1_dec, rs2_dec;
    logic [2:0]  funct3_dec;
    logic [31:0] imm_dec;
    logic [3:0]  alu_op_dec;
    logic [1:0]  alu_a_sel_dec;
    logic        alu_b_sel_dec;
    logic        is_m_dec;
    logic        is_csr_dec;
    logic [11:0] csr_addr_dec;
    logic        is_ecall_dec, is_ebreak_dec, is_mret_dec;
    logic        reg_write_dec, mem_read_dec, mem_write_dec, mem_to_reg_dec;
    logic        branch_dec, jump_dec, is_jalr_dec, branch_take_on_zero_dec;

    decoder u_dec (
        .instr              (instr_id),
        .opcode             (opcode_id),
        .rd                 (rd_dec),
        .rs1                (rs1_dec),
        .rs2                (rs2_dec),
        .funct3             (funct3_dec),
        .imm                (imm_dec),
        .alu_op             (alu_op_dec),
        .alu_a_sel          (alu_a_sel_dec),
        .alu_b_sel          (alu_b_sel_dec),
        .is_m               (is_m_dec),
        .is_csr             (is_csr_dec),
        .csr_addr           (csr_addr_dec),
        .is_ecall           (is_ecall_dec),
        .is_ebreak          (is_ebreak_dec),
        .is_mret            (is_mret_dec),
        .reg_write          (reg_write_dec),
        .mem_read           (mem_read_dec),
        .mem_write          (mem_write_dec),
        .mem_to_reg         (mem_to_reg_dec),
        .branch             (branch_dec),
        .jump               (jump_dec),
        .is_jalr            (is_jalr_dec),
        .branch_take_on_zero(branch_take_on_zero_dec)
    );

    logic [31:0] rs1_val_d, rs2_val_d;
    logic [31:0] rs1_val_id_eff, rs2_val_id_eff;

    regfile u_rf (
        .clk    (clk),
        .we     (reg_write_wb),
        .waddr  (rd_wb),
        .wdata  (wb_data),
        .raddr1 (rs1_dec),
        .rdata1 (rs1_val_d),
        .raddr2 (rs2_dec),
        .rdata2 (rs2_val_d)
    );

    always_comb begin
        rs1_val_id_eff = rs1_val_d;
        rs2_val_id_eff = rs2_val_d;
        if (mem_wb_valid && reg_write_wb && rd_wb != 5'd0 && rd_wb == rs1_dec)
            rs1_val_id_eff = wb_data;
        if (mem_wb_valid && reg_write_wb && rd_wb != 5'd0 && rd_wb == rs2_dec)
            rs2_val_id_eff = wb_data;
    end

    // Hazards
    logic [1:0] fwd_a_ex, fwd_b_ex;
    logic       stall_load_use;
    logic       branch_taken_ex, jump_taken_ex;
    logic [31:0] branch_target_ex, jump_target_ex, redirect_pc;
    logic       flush_if_id, flush_id_ex;

    assign stall_load_use = id_ex_valid && mem_read_ex && (rd_ex != 5'd0) &&
                            if_id_valid && ((rs1_dec == rd_ex) || (rs2_dec == rd_ex));

    always_comb begin
        fwd_a_ex = 2'b00;
        fwd_b_ex = 2'b00;

        if (ex_mem_valid && reg_write_ex_mem && rd_ex_mem != 5'd0 &&
            !mem_read_ex_mem && rd_ex_mem == rs1_ex)
            fwd_a_ex = 2'b01;
        else if (mem_wb_valid && reg_write_wb && rd_wb != 5'd0 && rd_wb == rs1_ex)
            fwd_a_ex = 2'b10;

        if (ex_mem_valid && reg_write_ex_mem && rd_ex_mem != 5'd0 &&
            !mem_read_ex_mem && rd_ex_mem == rs2_ex)
            fwd_b_ex = 2'b01;
        else if (mem_wb_valid && reg_write_wb && rd_wb != 5'd0 && rd_wb == rs2_ex)
            fwd_b_ex = 2'b10;
    end

    // EX
    logic [31:0] alu_a_raw, alu_b_raw, alu_a_ex, alu_b_ex;
    logic [31:0] alu_result_ex, muldiv_result, ex_result;
    logic [31:0] rs2_val_ex_fwd;
    logic        alu_zero;

    always_comb begin
        case (fwd_a_ex)
            2'b01: alu_a_raw = alu_result_ex_mem;
            2'b10: alu_a_raw = wb_data;
            default: alu_a_raw = rs1_val_ex;
        endcase
        case (fwd_b_ex)
            2'b01: alu_b_raw = alu_result_ex_mem;
            2'b10: alu_b_raw = wb_data;
            default: alu_b_raw = rs2_val_ex;
        endcase

        case (fwd_b_ex)
            2'b01: rs2_val_ex_fwd = alu_result_ex_mem;
            2'b10: rs2_val_ex_fwd = wb_data;
            default: rs2_val_ex_fwd = rs2_val_ex;
        endcase

        case (alu_a_sel_ex)
            2'd0: alu_a_ex = alu_a_raw;
            2'd1: alu_a_ex = pc_ex;
            2'd2: alu_a_ex = 32'd0;
            default: alu_a_ex = 32'd0;
        endcase
        alu_b_ex = alu_b_sel_ex ? imm_ex : alu_b_raw;
    end

    alu u_alu (
        .a      (alu_a_ex),
        .b      (alu_b_ex),
        .op     (alu_op_ex),
        .result (alu_result_ex),
        .zero   (alu_zero)
    );

    muldiv u_muldiv (
        .a      (alu_a_ex),
        .b      (alu_b_ex),
        .funct3 (funct3_ex),
        .result (muldiv_result)
    );

    // CSR + trap
    logic [31:0] csr_rdata;
    logic        csr_we;
    logic [31:0] csr_wdata;
    logic [31:0] csr_operand;
    logic        csr_use_imm;

    assign csr_use_imm = funct3_ex[2];
        assign csr_operand = csr_use_imm ? {27'b0, rs1_ex} : alu_a_raw;

    always_comb begin
        case (funct3_ex)
            3'b001, 3'b101: csr_wdata = csr_operand;
            3'b010, 3'b110: csr_wdata = csr_rdata | csr_operand;
            3'b011, 3'b111: csr_wdata = csr_rdata & ~csr_operand;
            default:        csr_wdata = csr_rdata;
        endcase
    end

    assign csr_we = is_csr_ex && (
        (funct3_ex == 3'b001) || (funct3_ex == 3'b101) ||
        ((funct3_ex == 3'b010 || funct3_ex == 3'b011) && (rs1_ex != 5'd0)) ||
        ((funct3_ex == 3'b110 || funct3_ex == 3'b111) && (rs1_ex != 5'd0))
    );

    // Trap signals
    logic        trap_enter, trap_mret;
    logic [31:0] trap_pc, trap_cause, mtvec_out, mepc_out;

    assign trap_enter = is_ecall_ex || is_ebreak_ex;
    assign trap_mret  = is_mret_ex;
    assign trap_pc    = pc_ex;
    assign trap_cause = is_ecall_ex ? 32'd11 : 32'd3;

    csr_file u_csr (
        .clk        (clk),
        .rst_n      (rst_n),
        .csr_addr   (csr_addr_ex),
        .csr_we     (csr_we),
        .csr_wdata  (csr_wdata),
        .csr_rdata  (csr_rdata),
        .trap_enter (trap_enter),
        .trap_pc    (trap_pc),
        .trap_cause (trap_cause),
        .trap_mret  (trap_mret),
        .mtvec_out  (mtvec_out),
        .mepc_out   (mepc_out)
    );

    assign ex_result = is_csr_ex ? csr_rdata :
                       is_m_ex   ? muldiv_result : alu_result_ex;

    assign branch_target_ex = pc_ex + imm_ex;
    assign jump_target_ex   = is_jalr_ex ? (alu_result_ex & ~32'd1) : alu_result_ex;

    assign branch_taken_ex = branch_ex && (alu_zero == branch_take_on_zero_ex);
    assign jump_taken_ex   = jump_ex;

    always_comb begin
        if (trap_enter)
            redirect_pc = mtvec_out;
        else if (trap_mret)
            redirect_pc = mepc_out;
        else if (branch_taken_ex)
            redirect_pc = branch_target_ex;
        else if (jump_taken_ex)
            redirect_pc = jump_target_ex;
        else
            redirect_pc = pc_if + 32'd4;
    end

    assign flush_if_id = trap_enter || trap_mret || branch_taken_ex || jump_taken_ex;
    assign flush_id_ex = trap_enter || trap_mret || branch_taken_ex || jump_taken_ex;

    // MEM + UART
    logic [31:0] dmem_rdata;
    logic        is_uart_mem;
    logic        dmem_we_eff;
    logic [31:0] mem_read_data;
    logic [13:0] uart_word;

    assign uart_word = alu_result_ex_mem[15:2];
    assign is_uart_mem = (alu_result_ex_mem[31:4] == 28'hFFFF000);
    assign dmem_we_eff = mem_write_ex_mem && !is_uart_mem;

    assign uart_we    = ex_mem_valid && mem_write_ex_mem && is_uart_mem;
    assign uart_wdata = rs2_val_ex_mem[7:0];

    always_comb begin
        if (is_uart_mem && mem_read_ex_mem) begin
            case (uart_word)
                14'h0001: mem_read_data = {24'b0, uart_rx_data};
                14'h0002: mem_read_data = {31'b0, uart_rx_valid};
                default:  mem_read_data = 32'b0;
            endcase
        end else begin
            mem_read_data = dmem_rdata;
        end
    end

    assign uart_rx_read = ex_mem_valid && mem_read_ex_mem && is_uart_mem &&
                          (uart_word == 14'h0001);

    dmem u_dmem (
        .clk   (clk),
        .we    (dmem_we_eff),
        .addr  (alu_result_ex_mem),
        .wdata (rs2_val_ex_mem),
        .rdata (dmem_rdata)
    );

    // WB
    assign wb_data = (mem_to_reg_mem && mem_read_mem) ? dmem_rdata_mem :
                     jump_mem ? pc_plus4_mem : alu_result_mem;
    assign rd_wb = rd_mem;
    assign reg_write_wb = reg_write_mem;

    // Pipeline regs
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc_if <= 0; instr_if <= 0; pc_id <= 0; instr_id <= 0; if_id_valid <= 0;

            pc_ex <= 0; rs1_val_ex <= 0; rs2_val_ex <= 0; imm_ex <= 0;
            rs1_ex <= 0; rs2_ex <= 0; rd_ex <= 0; funct3_ex <= 0;
            is_m_ex <= 0; is_csr_ex <= 0; csr_addr_ex <= 0;
            is_ecall_ex <= 0; is_ebreak_ex <= 0; is_mret_ex <= 0;
            alu_op_ex <= 0; alu_a_sel_ex <= 0; alu_b_sel_ex <= 0;
            reg_write_ex <= 0; mem_read_ex <= 0; mem_write_ex <= 0; mem_to_reg_ex <= 0;
            branch_ex <= 0; jump_ex <= 0; is_jalr_ex <= 0; branch_take_on_zero_ex <= 0;
            id_ex_valid <= 0;

            alu_result_ex_mem <= 0; rs2_val_ex_mem <= 0; pc_plus4_ex <= 0; rd_ex_mem <= 0;
            reg_write_ex_mem <= 0; mem_read_ex_mem <= 0; mem_write_ex_mem <= 0;
            mem_to_reg_ex_mem <= 0; branch_ex_mem <= 0; jump_ex_mem <= 0; is_jalr_ex_mem <= 0;
            alu_zero_ex <= 0; branch_take_on_zero_ex_mem <= 0; ex_mem_valid <= 0;

            alu_result_mem <= 0; dmem_rdata_mem <= 0; pc_plus4_mem <= 0; rd_mem <= 0;
            reg_write_mem <= 0; mem_read_mem <= 0; mem_write_mem <= 0; mem_to_reg_mem <= 0;
            branch_mem <= 0; jump_mem <= 0; is_jalr_mem <= 0; mem_wb_valid <= 0;
        end else begin
            if (!stall_load_use) begin
                if (flush_if_id) begin
                    pc_if <= redirect_pc;
                    if_id_valid <= 0;
                    instr_id <= 0;
                end else begin
                    pc_if <= pc_if + 32'd4;
                    instr_id <= instr;
                    pc_id <= pc_if;
                    if_id_valid <= 1;
                end
            end

            if (stall_load_use || flush_id_ex) begin
                id_ex_valid <= 0;
                reg_write_ex <= 0; mem_read_ex <= 0; mem_write_ex <= 0; mem_to_reg_ex <= 0;
                branch_ex <= 0; jump_ex <= 0; is_jalr_ex <= 0; branch_take_on_zero_ex <= 0;
                is_m_ex <= 0; is_csr_ex <= 0; csr_addr_ex <= 0;
                is_ecall_ex <= 0; is_ebreak_ex <= 0; is_mret_ex <= 0;
                funct3_ex <= 0;
                alu_op_ex <= 0; alu_a_sel_ex <= 0; alu_b_sel_ex <= 0;
            end else begin
                id_ex_valid <= if_id_valid;
                pc_ex <= pc_id;
                rs1_val_ex <= rs1_val_id_eff;
                rs2_val_ex <= rs2_val_id_eff;
                imm_ex <= imm_dec;
                rs1_ex <= rs1_dec;
                rs2_ex <= rs2_dec;
                rd_ex <= rd_dec;
                funct3_ex <= funct3_dec;
                is_m_ex <= is_m_dec;
                is_csr_ex <= is_csr_dec;
                csr_addr_ex <= csr_addr_dec;
                is_ecall_ex <= is_ecall_dec;
                is_ebreak_ex <= is_ebreak_dec;
                is_mret_ex <= is_mret_dec;
                alu_op_ex <= alu_op_dec;
                alu_a_sel_ex <= alu_a_sel_dec;
                alu_b_sel_ex <= alu_b_sel_dec;
                reg_write_ex <= reg_write_dec;
                mem_read_ex <= mem_read_dec;
                mem_write_ex <= mem_write_dec;
                mem_to_reg_ex <= mem_to_reg_dec;
                branch_ex <= branch_dec;
                jump_ex <= jump_dec;
                is_jalr_ex <= is_jalr_dec;
                branch_take_on_zero_ex <= branch_take_on_zero_dec;
            end

            ex_mem_valid <= id_ex_valid;
            alu_result_ex_mem <= ex_result;
            rs2_val_ex_mem <= rs2_val_ex_fwd;
            pc_plus4_ex <= pc_ex + 32'd4;
            rd_ex_mem <= rd_ex;
            reg_write_ex_mem <= reg_write_ex;
            mem_read_ex_mem <= mem_read_ex;
            mem_write_ex_mem <= mem_write_ex;
            mem_to_reg_ex_mem <= mem_to_reg_ex;
            branch_ex_mem <= branch_ex;
            jump_ex_mem <= jump_ex;
            is_jalr_ex_mem <= is_jalr_ex;
            alu_zero_ex <= alu_zero;
            branch_take_on_zero_ex_mem <= branch_take_on_zero_ex;

            mem_wb_valid <= ex_mem_valid;
            alu_result_mem <= alu_result_ex_mem;
            dmem_rdata_mem <= mem_read_data;
            pc_plus4_mem <= pc_plus4_ex;
            rd_mem <= rd_ex_mem;
            reg_write_mem <= reg_write_ex_mem;
            mem_read_mem <= mem_read_ex_mem;
            mem_write_mem <= mem_write_ex_mem;
            mem_to_reg_mem <= mem_to_reg_ex_mem;
            branch_mem <= branch_ex_mem;
            jump_mem <= jump_ex_mem;
            is_jalr_mem <= is_jalr_ex_mem;
        end
    end

    assign halt = jump_taken_ex && (jump_target_ex == pc_ex);

endmodule
