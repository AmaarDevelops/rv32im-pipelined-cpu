#!/usr/bin/env python3
"""Random program generator for RV32IM fuzzer. Emits ASM text."""
import random


def gen_program(rng, n_instr=25):
    """Return (asm_text, seed). Forward-only control flow (no infinite loops)."""
    seed = rng.randint(0, 2**31 - 1)
    r = random.Random(seed)
    lines = [f'# fuzz seed={seed}']

    # Prologue: init all 31 registers
    for reg in range(1, 32):
        imm = r.randint(-100, 100)
        lines.append(f'addi x{reg}, x0, {imm}')

    # Zero dmem so lw from unwritten words returns 0, not X
    for addr in range(0, 64*4, 4):
        lines.append(f'sw x0, {addr}(x0)')

    def rd(): return r.randint(1, 31)
    def rs(): return r.randint(0, 31)

    for _ in range(n_instr):
        kind = r.choice(['R', 'I', 'SHIFT', 'LD', 'ST', 'BR', 'J', 'JALR', 'U'])

        if kind == 'R':
            ops = ['add', 'sub', 'and', 'or', 'xor', 'sll', 'srl', 'sra', 'slt', 'sltu',
                   'mul', 'mulh', 'mulhsu', 'mulhu', 'div', 'divu', 'rem', 'remu']
            lines.append(f'{r.choice(ops)} x{rd()}, x{rs()}, x{rs()}')

        elif kind == 'I':
            ops = ['addi', 'andi', 'ori', 'xori', 'slti', 'sltiu']
            imm = r.randint(-2048, 2047)
            lines.append(f'{r.choice(ops)} x{rd()}, x{rs()}, {imm}')

        elif kind == 'SHIFT':
            op = r.choice(['slli', 'srli', 'srai'])
            shamt = r.randint(0, 31)
            lines.append(f'{op} x{rd()}, x{rs()}, {shamt}')

        elif kind == 'LD':
            imm = r.randint(-64, 63) * 4
            lines.append(f'lw x{rd()}, {imm}(x{rs()})')

        elif kind == 'ST':
            imm = r.randint(-64, 63) * 4
            lines.append(f'sw x{rs()}, {imm}(x{rs()})')

        elif kind == 'BR':
            op = r.choice(['beq', 'bne', 'blt', 'bge', 'bltu', 'bgeu'])
            lines.append(f'{op} x{rs()}, x{rs()}, 8')
            lines.append(f'addi x{r.randint(1,31)}, x0, {r.randint(-50,50)}')
            lines.append(f'addi x{r.randint(1,31)}, x0, {r.randint(-50,50)}')

        elif kind == 'J':
            lines.append(f'jal x{rd()}, 8')
            lines.append(f'addi x{r.randint(1,31)}, x0, {r.randint(-50,50)}')
            lines.append(f'addi x{r.randint(1,31)}, x0, {r.randint(-50,50)}')

        elif kind == 'JALR':
            # auipc sets x_tmp = PC of auipc; jalr jumps to x_tmp + 16
            # which skips the two addi instructions after it (forward jump)
            tmp = r.randint(1, 31)
            rd_j = r.randint(1, 31)
            lines.append(f'auipc x{tmp}, 0')
            lines.append(f'jalr x{rd_j}, 16(x{tmp})')
            lines.append(f'addi x{r.randint(1,31)}, x0, {r.randint(-50,50)}')
            lines.append(f'addi x{r.randint(1,31)}, x0, {r.randint(-50,50)}')

        elif kind == 'U':
            hi20 = r.randint(0, 0xFFFFF)
            op = r.choice(['lui', 'auipc'])
            lines.append(f'{op} x{rd()}, 0x{hi20:x}')

    lines.append('jal x0, 0')
    return '\n'.join(lines) + '\n', seed
