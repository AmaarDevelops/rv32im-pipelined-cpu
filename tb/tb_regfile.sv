`timescale 1ns/1ps

module tb_regfile;
    logic        clk;
    logic        we;
    logic [4:0]  waddr, raddr1, raddr2;
    logic [31:0] wdata, rdata1, rdata2;

    regfile u_rf (
        .clk(clk),
        .we(we), .waddr(waddr), .wdata(wdata),
        .raddr1(raddr1), .rdata1(rdata1),
        .raddr2(raddr2), .rdata2(rdata2)
    );

    always #5 clk = ~clk;

    task automatic check(input logic [31:0] exp1, input logic [31:0] exp2, input string name);
        if (rdata1 !== exp1 || rdata2 !== exp2) begin
            $display("FAIL %s: r1=%h (exp %h), r2=%h (exp %h)",
                     name, rdata1, exp1, rdata2, exp2);
        end else begin
            $display("PASS %s: r1=%h r2=%h", name, rdata1, rdata2);
        end
    endtask

    task automatic wr(input logic [4:0] a, input logic [31:0] d);
        @(negedge clk);
        we = 1'b1; waddr = a; wdata = d;
        @(posedge clk); #1;
        we = 1'b0;
    endtask

    initial begin
        clk = 0; we = 0; waddr = 0; wdata = 0;
        raddr1 = 0; raddr2 = 0;

        // 1. x0 hardwired zero
        wr(5'd0, 32'hDEAD_BEEF);
        raddr1 = 5'd0; raddr2 = 5'd0; #1;
        check(32'd0, 32'd0, "x0 write ignored, reads 0");

        // 2. basic write/read
        wr(5'd1, 32'hA5A5_5A5A);
        wr(5'd2, 32'h1234_5678);
        raddr1 = 5'd1; raddr2 = 5'd2; #1;
        check(32'hA5A5_5A5A, 32'h1234_5678, "write/read x1, x2");

        // 3. dual read same reg
        raddr1 = 5'd1; raddr2 = 5'd1; #1;
        check(32'hA5A5_5A5A, 32'hA5A5_5A5A, "dual read same reg");

        // 4. x31 write/read, x0 still zero
        wr(5'd31, 32'hFFFF_FFFF);
        raddr1 = 5'd31; raddr2 = 5'd0; #1;
        check(32'hFFFF_FFFF, 32'd0, "write/read x31, x0=0");

        // 5. we=0 suppress — first initialize x5, then attempt write, check unchanged
        wr(5'd5, 32'd0);                                // x5 = 0
        @(negedge clk);
        we = 1'b0; waddr = 5'd5; wdata = 32'hCAFE_BABE; // attempt write with we=0
        @(posedge clk); #1;
        we = 1'b0;
        raddr1 = 5'd5; raddr2 = 5'd0; #1;
        check(32'd0, 32'd0, "we=0 write suppressed (x5 still 0)");

        $display("Regfile tests complete.");
        $finish;
    end
endmodule
