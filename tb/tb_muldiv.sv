`timescale 1ns/1ps

module tb_muldiv;
    logic [31:0] a, b, result;
    logic [2:0]  funct3;

    muldiv u_dut (.a(a), .b(b), .funct3(funct3), .result(result));

    task automatic chk(input logic [31:0] ea, input logic [31:0] eb,
                        input logic [2:0] f3, input logic [31:0] exp, input string name);
        a = ea; b = eb; funct3 = f3; #1;
        if (result !== exp) $display("FAIL %s: got %h exp %h", name, result, exp);
        else $display("PASS %s = %h", name, result);
    endtask

    initial begin
        chk(32'd7, 32'd3, 3'b000, 32'd21,        "MUL 7*3");
        chk(32'hFFFFFFFF, 32'd2, 3'b000, 32'hFFFFFFFE, "MUL -1*2 low");

        chk(32'h80000000, 32'h80000000, 3'b001, 32'h40000000, "MULH -2^31*-2^31");
        chk(32'hFFFFFFFF, 32'd2,       3'b010, 32'hFFFFFFFF, "MULHSU -1*2");
        chk(32'hFFFFFFFF, 32'hFFFFFFFF,3'b011, 32'hFFFFFFFE, "MULHU max*max");

        chk(32'hFFFFFFF9, 32'd3, 3'b100, 32'hFFFFFFFE, "DIV -7/3");
        chk(32'hFFFFFFF9, 32'd3, 3'b110, 32'hFFFFFFFF, "REM -7%3");

        chk(32'hFFFFFFFF, 32'd2, 3'b101, 32'h7FFFFFFF, "DIVU max/2");
        chk(32'hFFFFFFFF, 32'd2, 3'b111, 32'd1,        "REMU max%2");

        chk(32'd5, 32'd0, 3'b100, 32'hFFFFFFFF, "DIV by zero");
        chk(32'd5, 32'd0, 3'b110, 32'd5,        "REM by zero");
        chk(32'd5, 32'd0, 3'b101, 32'hFFFFFFFF, "DIVU by zero");
        chk(32'd5, 32'd0, 3'b111, 32'd5,        "REMU by zero");

        chk(32'h80000000, 32'hFFFFFFFF, 3'b100, 32'h80000000, "DIV signed overflow");
        chk(32'h80000000, 32'hFFFFFFFF, 3'b110, 32'd0,        "REM signed overflow");

        $display("muldiv tests complete.");
        $finish;
    end
endmodule
