`timescale 1ns/1ps

module imem (
    input  logic [31:0] addr,
    output logic [31:0] instr
);

    logic [31:0] mem [0:63];
    assign instr = mem[addr[7:2]];

    initial begin
        // 0x00: addi x1, x0, 7        x1 = 7
        // 0x04: addi x2, x0, 3        x2 = 3
        // 0x08: mul  x3, x1, x2       x3 = 21
        // 0x0C: div  x4, x1, x2       x4 = 2
        // 0x10: rem  x5, x1, x2       x5 = 1
        // 0x14: addi x6, x0, -7       x6 = -7
        // 0x18: div  x7, x6, x2       x7 = -2  (0xFFFFFFFE)
        // 0x1C: rem  x8, x6, x2       x8 = -1  (0xFFFFFFFF)
        // 0x20: jal  x0, 0            halt
        mem[0] = 32'h00700093; // addi x1,x0,7
        mem[1] = 32'h00300113; // addi x2,x0,3
        mem[2] = 32'h022081B3; // mul  x3,x1,x2
        mem[3] = 32'h0220C233; // div  x4,x1,x2
        mem[4] = 32'h0220E2B3; // rem  x5,x1,x2
        mem[5] = 32'hFF900313; // addi x6,x0,-7
        mem[6] = 32'h022343B3; // div  x7,x6,x2
        mem[7] = 32'h02236433; // rem  x8,x6,x2
        mem[8] = 32'h0000006F; // jal x0,0
    end

endmodule
