`timescale 1ns/1ps

module tb_cpu;
    logic        clk, rst_n;
    logic [31:0] pc_out;
    logic        halt;

    cpu u_cpu (
        .clk    (clk),
        .rst_n  (rst_n),
        .pc_out (pc_out),
        .halt   (halt)
    );

    always #5 clk = ~clk;

    task automatic check(input logic [31:0] got, input logic [31:0] exp, input string name);
        if (got !== exp) $display("FAIL %s: got %0d (0x%h), expected %0d (0x%h)", name, got, got, exp, exp);
        else $display("PASS %s = %0d (0x%h)", name, got, got);
    endtask

    initial begin
        $dumpfile("cpu.vcd");
        $dumpvars(0, tb_cpu);

        clk = 0; rst_n = 0;
        #20 rst_n = 1;

        repeat (40) @(posedge clk);
        #1;

        $display("=== Branch test (sum 1..10) ===");
        $display("PC = 0x%h, halt = %b", pc_out, halt);
        check(u_cpu.u_rf.regs[1], 32'd55, "x1 (sum 1..10)");
        check(u_cpu.u_rf.regs[2], 32'd11, "x2 (i after loop)");
        check(u_cpu.u_rf.regs[3], 32'd11, "x3 (limit)");
        check(pc_out, 32'h00000018, "PC (halt address)");
        if (halt !== 1'b1) $display("FAIL halt = %b, expected 1", halt);
        else $display("PASS halt = 1");
        $display("Branch test complete.");
        $finish;
    end

endmodule
