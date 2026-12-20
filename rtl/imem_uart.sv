`timescale 1ns/1ps

module imem (
    input  logic [31:0] addr,
    output logic [31:0] instr
);

    logic [31:0] mem [0:63];
    assign instr = mem[addr[7:2]];

    initial begin
        mem[0] = 32'hFFFF02B7; // lui  x5, 0xFFFF0   (x5 = 0xFFFF0000)
        mem[1] = 32'h04800313; // addi x6, x0, 'H'   (72)
        mem[2] = 32'h0062A023; // sw   x6, 0(x5)
        mem[3] = 32'h04900313; // addi x6, x0, 'I'   (73)
        mem[4] = 32'h0062A023; // sw   x6, 0(x5)
        mem[5] = 32'h00A00313; // addi x6, x0, '\n'  (10)
        mem[6] = 32'h0062A023; // sw   x6, 0(x5)
        mem[7] = 32'h0000006F; // jal  x0, 0         (halt)
    end

endmodule
