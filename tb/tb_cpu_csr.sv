`timescale 1ns/1ps

module tb_cpu_csr;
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
        .uart_wdata (uart_wdata),
        .uart_rx_valid (1'b0),
        .uart_rx_data  (8'd0),
        .uart_rx_read  ()
    );

    always #5 clk = ~clk;

    logic [7:0] recv [0:63];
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

    integer delta, i;

    initial begin
        $dumpfile("cpu_csr.vcd");
        $dumpvars(0, tb_cpu_csr);

        clk = 0; rst_n = 0;
        #20 rst_n = 1;

        repeat (2000) @(posedge clk);
        #1;
        $display("");

        $display("=== CSR / mcycle test ===");
        $display("captured %0d bytes", n);

        delta = 0;
        for (i = 0; i < n; i = i + 1) begin
            if (recv[i] >= 8'h30 && recv[i] <= 8'h39)
                delta = delta * 10 + (recv[i] - 8'h30);
        end
        $display("parsed delta = %0d cycles", delta);

        if (delta >= 390 && delta <= 410)
            $display("PASS delta in [390, 410] range");
        else
            $display("FAIL delta out of range: %0d", delta);

        if (!halt_seen) $display("FAIL halt_seen = 0");
        else $display("PASS halt_seen = 1");

        $display("CSR test complete.");
        $finish;
    end
endmodule
