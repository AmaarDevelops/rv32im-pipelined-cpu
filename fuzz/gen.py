#!/usr/bin/env python3
"""Random program generator for RV32IM fuzzer. Emits ASM text."""
import random


def gen_program(rng, n_instr=25):
    """Return (asm_text, seed). Program is forward-only (no infinite loops)."""
    seed = rng.randint(0, 2**31 - 1)
    r = random.Random(seed)
    lines = [f'# fuzz seed={seed}']

    # Prologue: initialize a few registers with small values so addresses are meaningful
    for reg in range(1,32):
        imm = r.randint(-100, 100)
        lines.append(f'addi x{reg}, x0, {imm}')
        
        # Also zero dmem so any lw from an unwritten word returns 0, not X
    for addr in range(0, 64*4, 4):
        lines.append(f'sw x0, {addr}(x0)')

    def rd(): return r.randint(1, 31)
    def rs(): return r.randint(0, 31)

    for _ in range(n_instr):
        kind = r.choice(['R', 'I', 'LD', 'ST', 'BR', 'J'])

        if kind == 'R':
            ops = [
                ('add',), ('sub',), ('and',), ('or',), ('xor',),
                ('sll',), ('srl',), ('sra',), ('slt',), ('sltu',),
                ('mul',), ('mulh',), ('mulhsu',), ('mulhu',),
                ('div',), ('divu',), ('rem',), ('remu',),
            ]
            lines.append(f'{r.choice(ops)[0]} x{rd()}, x{rs()}, x{rs()}')

        elif kind == 'I':
            ops = ['addi', 'andi', 'ori', 'xori', 'slti', 'sltiu']
            imm = r.randint(-2048, 2047)
            lines.append(f'{r.choice(ops)} x{rd()}, x{rs()}, {imm}')

        elif kind == 'LD':
            imm = r.randint(-64, 63) * 4
            lines.append(f'lw x{rd()}, {imm}(x{rs()})')

        elif kind == 'ST':
            imm = r.randint(-64, 63) * 4
            lines.append(f'sw x{rs()}, {imm}(x{rs()})')

        elif kind == 'BR':
            op = r.choice(['beq', 'bne', 'blt', 'bge', 'bltu', 'bgeu'])
            lines.append(f'{op} x{rs()}, x{rs()}, 8')   # skip next 2
            lines.append(f'addi x{r.randint(1,31)}, x0, {r.randint(-50,50)}')
            lines.append(f'addi x{r.randint(1,31)}, x0, {r.randint(-50,50)}')

        elif kind == 'J':
            lines.append(f'jal x{rd()}, 8')             # skip next 2
            lines.append(f'addi x{r.randint(1,31)}, x0, {r.randint(-50,50)}')
            lines.append(f'addi x{r.randint(1,31)}, x0, {r.randint(-50,50)}')

    lines.append('jal x0, 0')   # halt
    return '\n'.join(lines) + '\n', seed
