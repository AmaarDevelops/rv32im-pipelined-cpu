`timescale 1ns/1ps

module tb_cpu_pipe;
    logic        clk, rst_n;
    logic [31:0] pc_out;
    logic        halt, halt_seen;

    cpu_pipe u_cpu (.clk(clk), .rst_n(rst_n), .pc_out(pc_out), .halt(halt),
                    .uart_we(), .uart_wdata());

    always #5 clk = ~clk;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) halt_seen <= 1'b0;
        else if (halt) halt_seen <= 1'b1;
    end

    task automatic check(input logic [31:0] got, input logic [31:0] exp, input string name);
        if (got !== exp) $display("FAIL %s: got %0d (0x%h), expected %0d (0x%h)", name, got, got, exp, exp);
        else $display("PASS %s = %0d (0x%h)", name, got, got);
    endtask

    initial begin
        $dumpfile("cpu_pipe.vcd");
        $dumpvars(0, tb_cpu_pipe);
        clk = 0; rst_n = 0;
        #20 rst_n = 1;
        repeat (100) @(posedge clk);
        #1;
        $display("=== Pipelined branch test (sum 1..10) ===");
        check(u_cpu.u_rf.regs[1], 32'd55, "x1 (sum 1..10)");
        check(u_cpu.u_rf.regs[2], 32'd11, "x2 (i after loop)");
        check(u_cpu.u_rf.regs[3], 32'd11, "x3 (limit)");
        if (!halt_seen) $display("FAIL halt_seen = 0");
        else $display("PASS halt_seen = 1 (jal x0,0 reached EX)");
        $display("Pipeline test complete.");
        $finish;
    end
endmodule
