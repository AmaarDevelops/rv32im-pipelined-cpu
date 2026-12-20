`timescale 1ns/1ps

module tb_cpu_uart;
    logic        clk, rst_n;
    logic [31:0] pc_out;
    logic        halt, halt_seen;
    logic        uart_we;
    logic [7:0]  uart_wdata;

    cpu_pipe u_cpu (
        .clk        (clk),
        .rst_n      (rst_n),
        .pc_out     (pc_out),
        .halt       (halt),
        .uart_we    (uart_we),
        .uart_wdata (uart_wdata)
    );

    always #5 clk = ~clk;

    logic [7:0] recv [0:15];
    integer n = 0;

    // Testbench-only capture: use plain always (not always_ff)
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

    initial begin
        $dumpfile("cpu_uart.vcd");
        $dumpvars(0, tb_cpu_uart);

        clk = 0; rst_n = 0;
        #20 rst_n = 1;

        repeat (80) @(posedge clk);
        #1;
        $display("");

        $display("=== UART test ===");
        $display("captured %0d bytes: %02x %02x %02x", n,
                 recv[0], recv[1], recv[2]);
        if (n == 3 && recv[0] == 8'h48 && recv[1] == 8'h49 && recv[2] == 8'h0A)
            $display("PASS UART output = \"HI\\n\"");
        else
            $display("FAIL UART output mismatch");

        if (!halt_seen) $display("FAIL halt_seen = 0");
        else $display("PASS halt_seen = 1");

        $display("UART test complete.");
        $finish;
    end
endmodule
