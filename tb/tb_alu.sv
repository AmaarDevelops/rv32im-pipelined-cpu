`timescale 1ns/1ps

module tb_alu;
    logic [31:0] a, b, result;
    logic [3:0]  op;
    logic        zero;

    alu u_alu (.a(a), .b(b), .op(op), .result(result), .zero(zero));

    task automatic check(input logic [31:0] exp, input logic exp_zero, input string name);
        #1;
        if (result !== exp || zero !== exp_zero) begin
            $display("FAIL %s: a=%h b=%h op=%0d -> got %h zero=%b, expected %h zero=%b",
                     name, a, b, op, result, zero, exp, exp_zero);
        end else begin
            $display("PASS %s: %h", name, result);
        end
    endtask

    initial begin
        a = 32'd100; b = 32'd27; op = 4'b0000; check(32'd127, 1'b0, "ADD 100+27");
        a = 32'd5; b = 32'd5; op = 4'b0001; check(32'd0, 1'b1, "SUB 5-5");
        a = 32'hFFFF_FF00; b = 32'h0000_FF0F; op = 4'b0010; check(32'h0000_FF00, 1'b0, "AND");
        a = 32'hF000_0000; b = 32'h0000_000F; op = 4'b0011; check(32'hF000_000F, 1'b0, "OR");
        a = 32'hDEAD_BEEF; b = 32'hDEAD_BEEF; op = 4'b0100; check(32'd0, 1'b1, "XOR self");
        a = 32'd1; b = 32'd4; op = 4'b0101; check(32'd16, 1'b0, "SLL 1<<4");
        a = 32'h8000_0000; b = 32'd1; op = 4'b0110; check(32'h4000_0000, 1'b0, "SRL");
        a = 32'h8000_0000; b = 32'd1; op = 4'b0111; check(32'hC000_0000, 1'b0, "SRA");
        a = 32'hFFFF_FFFF; b = 32'd0; op = 4'b1000; check(32'd1, 1'b0, "SLT -1<0");
        a = 32'd0; b = 32'hFFFF_FFFF; op = 4'b1000; check(32'd0, 1'b1, "SLT 0<-1");
        a = 32'hFFFF_FFFF; b = 32'd0; op = 4'b1001; check(32'd0, 1'b1, "SLTU max<0");
        a = 32'd0; b = 32'hFFFF_FFFF; op = 4'b1001; check(32'd1, 1'b0, "SLTU 0<max");

        // Shift-amount test: only low 5 bits of b matter (RV32I spec)
        a = 32'd1; b = 32'd33; op = 4'b0101; check(32'd2, 1'b0, "SLL 1<<33 should equal 1<<1");

        $display("ALU tests complete.");
        $finish;
    end
endmodule
