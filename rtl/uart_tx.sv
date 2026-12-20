`timescale 1ns/1ps

module uart_tx (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       we,
    input  logic [7:0] wdata,
    output logic       tx_valid,
    output logic [7:0] tx_data
);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_valid <= 1'b0;
            tx_data  <= 8'd0;
        end else begin
            tx_valid <= we;
            if (we) tx_data <= wdata;
        end
    end

endmodule
