`timescale 1ns/1ps

// ============================================================================
// Module: imem
// Instruction memory (ROM), 64 words x 32 bits, combinational read
// Program: sum 1..10 -> x1 = 55 (tests branches end-to-end)
// ============================================================================

module imem (
    input  logic [31:0] addr,
    output logic [31:0] instr
);

    logic [31:0] mem [0:63];

    assign instr = mem[addr[7:2]];

    initial begin
        // sum 1..10 in x1
        // Expected final state: x1=55, x2=11, x3=11, PC=0x18, halt=1
        mem[0] = 32'h00000093;  // 0x00: addi x1, x0, 0     (sum = 0)
        mem[1] = 32'h00100113;  // 0x04: addi x2, x0, 1     (i = 1)
        mem[2] = 32'h00B00193;  // 0x08: addi x3, x0, 11    (limit = 11)
        mem[3] = 32'h002080B3;  // 0x0C: add  x1, x1, x2    (sum += i)
        mem[4] = 32'h00110113;  // 0x10: addi x2, x2, 1     (i++)
        mem[5] = 32'hFE314CE3;  // 0x14: blt  x2, x3, -8    (loop back to 0x0C)
        mem[6] = 32'h0000006F;  // 0x18: jal  x0, 0         (halt)
    end

endmodule
