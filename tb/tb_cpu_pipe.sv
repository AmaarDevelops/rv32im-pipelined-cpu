`timescale 1ns/1ps

module tb_cpu_pipe_m;
    logic        clk, rst_n;
    logic [31:0] pc_out;
    logic        halt, halt_seen;

    cpu_pipe u_cpu (.clk(clk), .rst_n(rst_n), .pc_out(pc_out), .halt(halt));

    always #5 clk = ~clk;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) halt_seen <= 0;
        else if (halt) halt_seen <= 1;
    end

    task automatic check(input logic [31:0] got, input logic [31:0] exp, input string name);
        if (got !== exp) $display("FAIL %s: got %0d (0x%h), expected %0d (0x%h)", name, got, got, exp, exp);
        else $display("PASS %s = %0d (0x%h)", name, got, got);
    endtask

    initial begin
        $dumpfile("cpu_pipe_m.vcd");
        $dumpvars(0, tb_cpu_pipe_m);

        clk = 0; rst_n = 0;
        #20 rst_n = 1;

        repeat (100) @(posedge clk);
        #1;

        $display("=== Pipelined RV32M test ===");
        check(u_cpu.u_rf.regs[3], 32'd21,          "x3 (7*3)");
        check(u_cpu.u_rf.regs[4], 32'd2,           "x4 (7/3)");
        check(u_cpu.u_rf.regs[5], 32'd1,           "x5 (7%3)");
        check(u_cpu.u_rf.regs[6], 32'hFFFFFFF9,    "x6 (-7)");
        check(u_cpu.u_rf.regs[7], 32'hFFFFFFFE,    "x7 (-7/3)");
        check(u_cpu.u_rf.regs[8], 32'hFFFFFFFF,    "x8 (-7%3)");
        if (!halt_seen) $display("FAIL halt_seen = 0");
        else $display("PASS halt_seen = 1");
        $display("RV32M pipeline test complete.");
        $finish;
    end
endmodule
