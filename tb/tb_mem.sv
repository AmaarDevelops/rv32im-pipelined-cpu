`timescale 1ns/1ps

module tb_mem;

    logic clk;
    logic [31:0] imem_addr, imem_instr;
    logic        dmem_we;
    logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;

    imem u_imem (
        .addr  (imem_addr),
        .instr (imem_instr)
    );

    dmem u_dmem (
        .clk   (clk),
        .we    (dmem_we),
        .addr  (dmem_addr),
        .wdata (dmem_wdata),
        .rdata (dmem_rdata)
    );

    always #5 clk = ~clk;

    initial begin
        clk = 0;
        dmem_we = 0; dmem_addr = 0; dmem_wdata = 0;
        imem_addr = 0;

        // ---- imem program contents ----
        $display("=== imem program ===");
        imem_addr = 32'h00; #1; if (imem_instr !== 32'h00500093) $display("FAIL imem[0]=%h", imem_instr); else $display("PASS [0x00] addi x1, x0, 5");
        imem_addr = 32'h04; #1; if (imem_instr !== 32'h00300113) $display("FAIL imem[1]=%h", imem_instr); else $display("PASS [0x04] addi x2, x0, 3");
        imem_addr = 32'h08; #1; if (imem_instr !== 32'h002081B3) $display("FAIL imem[2]=%h", imem_instr); else $display("PASS [0x08] add  x3, x1, x2");
        imem_addr = 32'h0C; #1; if (imem_instr !== 32'h00200213) $display("FAIL imem[3]=%h", imem_instr); else $display("PASS [0x0C] addi x4, x0, 2");
        imem_addr = 32'h10; #1; if (imem_instr !== 32'h004182B3) $display("FAIL imem[4]=%h", imem_instr); else $display("PASS [0x10] add  x5, x3, x4");
        imem_addr = 32'h14; #1; if (imem_instr !== 32'h00502023) $display("FAIL imem[5]=%h", imem_instr); else $display("PASS [0x14] sw   x5, 0(x0)");
        imem_addr = 32'h18; #1; if (imem_instr !== 32'h00002303) $display("FAIL imem[6]=%h", imem_instr); else $display("PASS [0x18] lw   x6, 0(x0)");
        imem_addr = 32'h1C; #1; if (imem_instr !== 32'h0000006F) $display("FAIL imem[7]=%h", imem_instr); else $display("PASS [0x1C] jal  x0, 0 (halt)");

        // ---- dmem write/read ----
        $display("=== dmem ===");
        @(negedge clk); dmem_we = 1; dmem_addr = 32'h00; dmem_wdata = 32'hDEAD_BEEF;
        @(posedge clk); #1;
        dmem_we = 0; dmem_addr = 32'h00; #1;
        if (dmem_rdata !== 32'hDEAD_BEEF) $display("FAIL dmem[0]=%h", dmem_rdata); else $display("PASS dmem[0] = %h", dmem_rdata);

        @(negedge clk); dmem_we = 1; dmem_addr = 32'h04; dmem_wdata = 32'h1234_5678;
        @(posedge clk); #1;
        dmem_we = 0; dmem_addr = 32'h04; #1;
        if (dmem_rdata !== 32'h1234_5678) $display("FAIL dmem[1]=%h", dmem_rdata); else $display("PASS dmem[1] = %h", dmem_rdata);

        // Confirm dmem[0] still intact (write to [1] didn't clobber [0])
        dmem_addr = 32'h00; #1;
        if (dmem_rdata !== 32'hDEAD_BEEF) $display("FAIL dmem[0] after write to [1]=%h", dmem_rdata); else $display("PASS dmem[0] still %h", dmem_rdata);

        $display("Memory tests complete.");
        $finish;
    end

endmodule
