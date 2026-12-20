`timescale 1ns/1ps

module tb_cpu_fib;
    logic        clk, rst_n;
    logic [31:0] pc_out;
    logic        halt, halt_seen;
    logic        uart_we;
    logic [7:0]  uart_wdata;

    cpu_pipe u_cpu (
        .clk(clk), .rst_n(rst_n), .pc_out(pc_out), .halt(halt),
        .uart_we(uart_we), .uart_wdata(uart_wdata)
    );

    always #5 clk = ~clk;

    logic [7:0] recv [0:127];
    integer n = 0;

    always @(posedge clk) begin
        if (rst_n && uart_we) begin
            $write("%c", uart_wdata);
            recv[n] = uart_wdata;
            n = n + 1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) halt_seen <= 1'b0;
        else if (halt) halt_seen <= 1'b1;
    end

    logic [7:0] exp [0:23];
    integer i;
    logic ok;

    initial begin
        exp[0]=8'h30; exp[1]=8'h20; exp[2]=8'h31; exp[3]=8'h20;
        exp[4]=8'h31; exp[5]=8'h20; exp[6]=8'h32; exp[7]=8'h20;
        exp[8]=8'h33; exp[9]=8'h20; exp[10]=8'h35; exp[11]=8'h20;
        exp[12]=8'h38; exp[13]=8'h20; exp[14]=8'h31; exp[15]=8'h33;
        exp[16]=8'h20; exp[17]=8'h32; exp[18]=8'h31; exp[19]=8'h20;
        exp[20]=8'h33; exp[21]=8'h34; exp[22]=8'h20; exp[23]=8'h0A;

        $dumpfile("cpu_fib.vcd");
        $dumpvars(0, tb_cpu_fib);

        clk = 0; rst_n = 0;
        #20 rst_n = 1;

        repeat (4000) @(posedge clk);
        #1;
        $display("");

        $display("=== Fibonacci UART test ===");
        $display("captured %0d bytes", n);

        ok = (n == 24);
        for (i = 0; i < 24; i = i + 1) begin
            if (i < n && recv[i] !== exp[i]) ok = 1'b0;
        end

        if (ok) $display("PASS Fibonacci UART output = \"0 1 1 2 3 5 8 13 21 34 \\n\"");
        else    $display("FAIL Fibonacci UART output mismatch");

        if (!halt_seen) $display("FAIL halt_seen = 0");
        else $display("PASS halt_seen = 1");

        $display("Fibonacci test complete.");
        $finish;
    end
endmodule
