`timescale 1ns/1ps
module muldiv (
    input  logic [31:0] a,
    input  logic [31:0] b,
    input  logic [2:0]  funct3,
    output logic [31:0] result
);
    assign result = 32'd0;
endmodule
