#!/usr/bin/env python3
import sys
sys.path.insert(0, '/mnt/c/oh/riscv-core/fuzz')
from golden import RV32

with open('/mnt/c/oh/riscv-core/fuzz/tests/latest.hex') as f:
    words = [int(l.strip(), 16) for l in f if l.strip()]

g = RV32(words)
orig = g.execute
log = []

def traced(instr):
    rd = (instr >> 7) & 0x1F
    opcode = instr & 0x7F
    old_rd_val = g.x[rd]
    old_dmem = list(g.mem)
    orig(instr)
    if rd != 0 and g.x[rd] != old_rd_val:
        log.append(f'WB rd={rd} val={g.x[rd]:08x}')
    if opcode == 0x23:
        for i in range(64):
            if g.mem[i] != old_dmem[i]:
                log.append(f'SW addr={i*4:08x} val={g.mem[i]:08x}')

g.execute = traced
while not g.halted:
    g.step()

for l in log:
    print(l)
