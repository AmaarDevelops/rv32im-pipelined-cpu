#!/usr/bin/env python3
"""
Python architectural (ISA-level) simulator for RV32IM.
Used as golden model for the fuzzer.

Models: 32 registers (x0 hardwired 0), PC, 64-word dmem, imem (unbounded).
Tracks coverage: opcode hits, edge cases, which registers get written.
"""


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def u32(v):
    return v & 0xFFFFFFFF


def sext(v, bits):
    if v & (1 << (bits - 1)):
        v -= (1 << bits)
    return v


class RV32:
    def __init__(self, program_words):
        self.x = [0] * 32
        self.pc = 0
        self.mem = [0] * 64
        self.dmem_written = [False] * 64
        self.imem = list(program_words)
        self.halted = False
        self.cov_opcodes = {}
        self.cov_edges = {}
        self.cov_reg_writes = {}

    def _edge(self, name):
        self.cov_edges[name] = self.cov_edges.get(name, 0) + 1

    def fetch(self):
        idx = self.pc >> 2
        if idx < len(self.imem):
            return self.imem[idx]
        return 0

    def run(self, max_instructions=10000):
        n = 0
        while not self.halted and n < max_instructions:
            self.step()
            n += 1
        return n

    def step(self):
        instr = self.fetch()
        opcode = instr & 0x7F
        funct3 = (instr >> 12) & 7
        funct7 = (instr >> 25) & 0x7F
        bit30 = (instr >> 30) & 1
        rd = (instr >> 7) & 0x1F

        # Canonical coverage key:
        # - R-type (0x33): funct7 is the op discriminator (M-ext uses funct7=0x01)
        # - Shift-immediate (0x13, funct3=5): bit30 distinguishes SRLI vs SRAI
        # - U-type / J-type: no funct3/funct7 discriminators
        # - All other I/S/B/LOAD: funct3 is the discriminator, funct7 is part of imm
        if opcode == 0x33:
            key = (opcode, funct3, funct7)
        elif opcode == 0x13 and funct3 == 5:
            key = (opcode, funct3, bit30)
        elif opcode in (0x37, 0x17, 0x6F, 0x67):
            key = (opcode, 0, 0)
        else:
            key = (opcode, funct3, 0)
        self.cov_opcodes[key] = self.cov_opcodes.get(key, 0) + 1

        self.execute(instr)
        self.x[0] = 0
        if rd != 0 and opcode in (0x37, 0x17, 0x6F, 0x67, 0x03, 0x13, 0x33):
            self.cov_reg_writes[rd] = self.cov_reg_writes.get(rd, 0) + 1

    def imm_i(self, instr):
        return sext((instr >> 20) & 0xFFF, 12)

    def imm_s(self, instr):
        v = ((instr >> 25) & 0x7F) << 5 | ((instr >> 7) & 0x1F)
        return sext(v, 12)

    def imm_b(self, instr):
        v = (((instr >> 31) & 1) << 12) \
          | (((instr >> 7) & 1) << 11) \
          | (((instr >> 25) & 0x3F) << 5) \
          | (((instr >> 8) & 0xF) << 1)
        return sext(v, 13)

    def imm_u(self, instr):
        return instr & 0xFFFFF000

    def imm_j(self, instr):
        v = (((instr >> 31) & 1) << 20) \
          | (((instr >> 12) & 0xFF) << 12) \
          | (((instr >> 20) & 1) << 11) \
          | (((instr >> 21) & 0x3FF) << 1)
        return sext(v, 21)

    def execute(self, instr):
        opcode = instr & 0x7F
        rd = (instr >> 7) & 0x1F
        funct3 = (instr >> 12) & 7
        rs1 = (instr >> 15) & 0x1F
        rs2 = (instr >> 20) & 0x1F
        funct7 = (instr >> 25) & 0x7F

        a = self.x[rs1]
        b = self.x[rs2]
        pc = self.pc
        next_pc = (pc + 4) & 0xFFFFFFFF

        if opcode == 0x33:
            if funct7 == 0x00:
                if funct3 == 0: r = u32(a + b)
                elif funct3 == 1: r = u32(a << (b & 0x1F))
                elif funct3 == 2: r = 1 if s32(a) < s32(b) else 0
                elif funct3 == 3: r = 1 if a < b else 0
                elif funct3 == 4: r = a ^ b
                elif funct3 == 5: r = a >> (b & 0x1F)
                elif funct3 == 6: r = a | b
                elif funct3 == 7: r = a & b
                else: r = 0
            elif funct7 == 0x20:
                if funct3 == 0: r = u32(a - b)
                elif funct3 == 5:
                    if a & 0x80000000: self._edge('sra_neg')
                    r = u32(s32(a) >> (b & 0x1F))
                else: r = 0
            elif funct7 == 0x01:
                if funct3 == 0: r = u32(s32(a) * s32(b))
                elif funct3 == 1: r = u32((s32(a) * s32(b)) >> 32)
                elif funct3 == 2: r = u32((s32(a) * b) >> 32)
                elif funct3 == 3: r = u32((a * b) >> 32)
                elif funct3 == 4: r = self._div(a, b)
                elif funct3 == 5: r = self._divu(a, b)
                elif funct3 == 6: r = self._rem(a, b)
                elif funct3 == 7: r = self._remu(a, b)
                else: r = 0
            else:
                r = 0
            self.x[rd] = u32(r)

        elif opcode == 0x13:
            imm = self.imm_i(instr)
            if funct3 == 0: r = u32(a + imm)
            elif funct3 == 1: r = u32(a << (imm & 0x1F))
            elif funct3 == 2: r = 1 if s32(a) < s32(imm) else 0
            elif funct3 == 3: r = 1 if a < u32(imm) else 0
            elif funct3 == 4: r = a ^ u32(imm)
            elif funct3 == 5:
                if (instr >> 30) & 1:
                    if a & 0x80000000: self._edge('sra_neg')
                    r = u32(s32(a) >> (imm & 0x1F))
                else:
                    r = a >> (imm & 0x1F)
            elif funct3 == 6: r = a | u32(imm)
            elif funct3 == 7: r = a & u32(imm)
            else: r = 0
            self.x[rd] = u32(r)

        elif opcode == 0x37:
            self.x[rd] = u32(self.imm_u(instr))

        elif opcode == 0x17:
            self.x[rd] = u32(pc + self.imm_u(instr))

        elif opcode == 0x03:
            imm = self.imm_i(instr)
            addr = u32(a + imm)
            word = (addr >> 2) & 0x3F
            self.x[rd] = self.mem[word]

        elif opcode == 0x23:
            imm = self.imm_s(instr)
            addr = u32(a + imm)
            word = (addr >> 2) & 0x3F
            self.mem[word] = b
            self.dmem_written[word] = True

        elif opcode == 0x63:
            imm = self.imm_b(instr)
            taken = False
            if funct3 == 0: taken = (a == b)
            elif funct3 == 1: taken = (a != b)
            elif funct3 == 4: taken = (s32(a) < s32(b))
            elif funct3 == 5: taken = (s32(a) >= s32(b))
            elif funct3 == 6: taken = (a < b)
            elif funct3 == 7: taken = (a >= b)
            if taken:
                self._edge('branch_taken')
                next_pc = u32(pc + imm)
            else:
                self._edge('branch_not_taken')

        elif opcode == 0x6F:
            self._edge('jal')
            imm = self.imm_j(instr)
            target = u32(pc + imm)
            self.x[rd] = u32(pc + 4)
            next_pc = target

        elif opcode == 0x67:
            self._edge('jalr')
            imm = self.imm_i(instr)
            target = u32((a + imm) & ~1)
            self.x[rd] = u32(pc + 4)
            next_pc = target

        else:
            pass

        if next_pc == pc and (opcode == 0x6F or opcode == 0x67):
            self.halted = True
            self.pc = pc
        else:
            self.pc = next_pc

    def _div(self, a, b):
        if b == 0:
            self._edge('div0')
            return 0xFFFFFFFF
        sa, sb = s32(a), s32(b)
        if sa == -0x80000000 and sb == -1:
            self._edge('div_overflow')
            return 0x80000000
        q_abs = abs(sa) // abs(sb)
        q = -q_abs if (sa < 0) ^ (sb < 0) else q_abs
        return u32(q)

    def _divu(self, a, b):
        if b == 0:
            self._edge('div0')
            return 0xFFFFFFFF
        return a // b

    def _rem(self, a, b):
        if b == 0:
            self._edge('rem0')
            return a
        sa, sb = s32(a), s32(b)
        if sa == -0x80000000 and sb == -1:
            self._edge('rem_overflow')
            return 0
        q_abs = abs(sa) // abs(sb)
        q = -q_abs if (sa < 0) ^ (sb < 0) else q_abs
        return u32(sa - q * sb)

    def _remu(self, a, b):
        if b == 0:
            self._edge('rem0')
            return a
        return a % b
