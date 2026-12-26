`timescale 1ns/1ps

module tb_fuzz;
    logic        clk, rst_n;
    logic [31:0] pc_out;
    logic        halt, halt_seen;

    cpu_pipe u_cpu (
        .clk           (clk),
        .rst_n         (rst_n),
        .pc_out        (pc_out),
        .halt          (halt),
        .uart_we       (),
        .uart_wdata    (),
        .uart_rx_valid (1'b0),
        .uart_rx_data  (8'd0),
        .uart_rx_read  ()
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (rst_n && u_cpu.id_ex_valid)
            $display("EX_PC %08x", u_cpu.pc_ex);
    end

    always @(posedge clk) begin
        if (rst_n) begin
            if (u_cpu.reg_write_wb)
                $display("WB rd=%0d val=%08x", u_cpu.rd_wb, u_cpu.wb_data);
            if (u_cpu.ex_mem_valid && u_cpu.mem_write_ex_mem && !u_cpu.is_uart_mem)
                $display("SW addr=%08x val=%08x", u_cpu.alu_result_ex_mem, u_cpu.rs2_val_ex_mem);
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) halt_seen <= 1'b0;
        else if (halt) halt_seen <= 1'b1;
    end

    integer i;

    initial begin
        clk = 0; rst_n = 0;
        #20 rst_n = 1;

        fork
            begin
                wait (halt_seen == 1'b1);
            end
            begin
                repeat (10000) @(posedge clk);
                $display("TIMEOUT");
            end
        join_any
        disable fork;

        repeat (5) @(posedge clk);
        #1;

        $display("=== STATE ===");
        for (i = 1; i <= 31; i = i + 1) $display("REG x%0d = %08x", i, u_cpu.u_rf.regs[i]);
        for (i = 0; i < 64; i = i + 1) $display("MEM %0d = %08x", i, u_cpu.u_dmem.mem[i]);
        $display("=== END ===");
        $finish;
    end
endmodule
