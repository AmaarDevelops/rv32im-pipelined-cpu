`timescale 1ns/1ps

module tb_cpu_uart_rx;
    logic        clk, rst_n;
    logic [31:0] pc_out;
    logic        halt, halt_seen;
    logic        uart_we;
    logic [7:0]  uart_wdata;
    logic        uart_rx_valid;
    logic [7:0]  uart_rx_data;
    logic        uart_rx_read;

    cpu_pipe u_cpu (
        .clk           (clk),
        .rst_n         (rst_n),
        .pc_out        (pc_out),
        .halt          (halt),
        .uart_we       (uart_we),
        .uart_wdata    (uart_wdata),
        .uart_rx_valid (uart_rx_valid),
        .uart_rx_data  (uart_rx_data),
        .uart_rx_read  (uart_rx_read)
    );

    always #5 clk = ~clk;

    // Capture echoed bytes on TX
    logic [7:0] tx_log [0:63];
    integer tx_n = 0;
    always @(posedge clk) begin
        if (rst_n && uart_we) begin
            tx_log[tx_n] = uart_wdata;
            tx_n = tx_n + 1;
            $write("%c", uart_wdata);
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) halt_seen <= 1'b0;
        else if (halt) halt_seen <= 1'b1;
    end

    // Handshake: present byte, wait for CPU to read, clear valid
    task automatic send_byte(input logic [7:0] b);
        uart_rx_data  = b;
        uart_rx_valid = 1'b1;
        @(posedge clk);
        while (!uart_rx_read) @(posedge clk);
        #1;                       // ensure RTL capture completes
        uart_rx_valid = 1'b0;
        @(posedge clk);
    endtask

    initial begin
        $dumpfile("cpu_uart_rx.vcd");
        $dumpvars(0, tb_cpu_uart_rx);

        clk = 0; rst_n = 0;
        uart_rx_valid = 0; uart_rx_data = 0;

        #20 rst_n = 1;

        repeat (10) @(posedge clk);

        // Send "hello\n"
        send_byte(8'h68);  // h
        send_byte(8'h65);  // e
        send_byte(8'h6C);  // l
        send_byte(8'h6C);  // l
        send_byte(8'h6F);  // o
        send_byte(8'h0A);  // \n

        // Let CPU finish echo + halt
        repeat (200) @(posedge clk);
        #1;
        $display("");

        $display("=== UART RX echo test ===");
        $display("captured %0d tx bytes", tx_n);

        if (tx_n == 6 &&
            tx_log[0] == 8'h68 && tx_log[1] == 8'h65 &&
            tx_log[2] == 8'h6C && tx_log[3] == 8'h6C &&
            tx_log[4] == 8'h6F && tx_log[5] == 8'h0A)
            $display("PASS UART RX echo = \"hello\\n\"");
        else
            $display("FAIL UART RX echo mismatch");

        if (!halt_seen) $display("FAIL halt_seen = 0");
        else $display("PASS halt_seen = 1");

        $display("UART RX test complete.");
        $finish;
    end
endmodule
