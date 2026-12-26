`timescale 1ns/1ps

module imem (
    input  logic [31:0] addr,
    output logic [31:0] instr
);
    logic [31:0] mem [0:511];
    assign instr = mem[addr[10:2]];
    initial begin
        $readmemh("fuzz_test.hex", mem);
    end
endmodule
