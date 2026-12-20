#!/usr/bin/env python3
"""
Minimal two-pass RV32IM + Zicsr assembler for rv32im-pipelined-cpu.

Features:
  - RV32I + RV32M instruction encoding
  - Zicsr: csrrw/s/c, csrrwi/si/ci + pseudos csrr/csrw/csrs/csrc/csrwi/csrsi/csrci
  - .equ / NAME = VALUE constants, labels (forward/backward branches), .word
  - Pseudo-ops: nop, mv, li, j, jr, ret, not, neg, beqz, bnez, bltz, bgez, blez, bgtz
  - rdcycle / rdmcycle shortcuts
  - x0..x31 + ABI register names, CSR names (cycle, mcycle, misa, mtvec, mepc, ...)
  - Comments #, //, ;    Char literals 'H' '\n' ' ' (quote-aware tokenizer)
  - Emits listing, .hex file, and a ready-to-drop SystemVerilog imem

Usage:
  python3 tools/asm.py program.s -o rtl/imem.sv --hex program.hex
"""

import argparse
import ast
import re
import sys


class AsmError(Exception):
    pass


ABI = {
    "zero": 0, "ra": 1, "sp": 2, "gp": 3, "tp": 4,
    "t0": 5, "t1": 6, "t2": 7,
    "s0": 8, "fp": 8, "s1": 9,
    "a0": 10, "a1": 11, "a2": 12, "a3": 13, "a4": 14, "a5": 15,
    "a6": 16, "a7": 17,
    "s2": 18, "s3": 19, "s4": 20, "s5": 21, "s6": 22, "s7": 23,
    "s8": 24, "s9": 25, "s10": 26, "s11": 27,
    "t3": 28, "t4": 29, "t5": 30, "t6": 31,
}

CSR_ADDRS = {
    "cycle":   0xC00, "cycleh":  0xC80,
    "mcycle":  0xB00, "mcycleh": 0xB80,
    "misa":    0x301,
    "mhartid": 0xF14,
    "mstatus": 0x300, "mstatush": 0x310,
    "mtvec":   0x305,
    "mepc":    0x341,
    "mcause":  0x342,
    "mtval":   0x343,
    "mie":     0x304,
    "mip":     0x344,
}


def reg(tok):
    tok = tok.strip()
    if re.fullmatch(r"x\d+", tok):
        n = int(tok[1:])
        if 0 <= n <= 31:
            return n
    if tok in ABI:
        return ABI[tok]
    raise AsmError(f"unknown register '{tok}'")


def num(tok, consts):
    tok = tok.strip()
    if tok.startswith("'"):
        try:
            v = ast.literal_eval(tok)
        except Exception:
            raise AsmError(f"bad char literal {tok}")
        if not isinstance(v, str) or len(v) != 1:
            raise AsmError(f"bad char literal {tok}")
        return ord(v)
    if tok in consts:
        return consts[tok]
    try:
        return int(tok, 0)
    except ValueError:
        pass
    try:
        return int(tok, 10)
    except ValueError:
        raise AsmError(f"cannot parse number/constant '{tok}'")


def csr_addr(tok, consts):
    tok = tok.strip()
    if tok in CSR_ADDRS:
        return CSR_ADDRS[tok]
    return num(tok, consts)


def tokenize(s):
    """Split on whitespace/commas, respecting single-quoted char literals."""
    toks, cur, in_q, i = [], [], False, 0
    while i < len(s):
        c = s[i]
        if in_q:
            cur.append(c)
            if c == "\\" and i + 1 < len(s):
                cur.append(s[i + 1]); i += 2; continue
            if c == "'":
                in_q = False
            i += 1; continue
        if c == "'":
            in_q = True; cur.append(c); i += 1; continue
        if c in " \t,":
            if cur:
                toks.append("".join(cur)); cur = []
            i += 1; continue
        cur.append(c); i += 1
    if cur:
        toks.append("".join(cur))
    return toks


def strip_comment(line):
    out, i, in_ch = [], 0, False
    while i < len(line):
        c = line[i]
        if in_ch:
            out.append(c)
            if c == "\\" and i + 1 < len(line):
                out.append(line[i + 1]); i += 2; continue
            if c == "'":
                in_ch = False
            i += 1
            continue
        if c == "'":
            in_ch = True; out.append(c); i += 1; continue
        if c == "#" or c == ";":
            break
        if c == "/" and i + 1 < len(line) and line[i + 1] == "/":
            break
        out.append(c); i += 1
    return "".join(out)


def chk_signed(v, bits, what):
    lo, hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    if not (lo <= v <= hi):
        raise AsmError(f"{what} out of range: {v} (must fit {bits}-bit signed)")
    return v & ((1 << bits) - 1)


def enc_r(funct7, rs2, rs1, funct3, rd, opcode):
    return ((funct7 & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | \
           ((funct3 & 7) << 12) | ((rd & 0x1F) << 7) | (opcode & 0x7F)


def enc_i(opcode, rd, funct3, rs1, imm12):
    return ((imm12 & 0xFFF) << 20) | ((rs1 & 0x1F) << 15) | ((funct3 & 7) << 12) | \
           ((rd & 0x1F) << 7) | (opcode & 0x7F)


def enc_s(opcode, funct3, rs1, rs2, imm12):
    imm12 &= 0xFFF
    return (((imm12 >> 5) & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | \
           ((funct3 & 7) << 12) | ((imm12 & 0x1F) << 7) | (opcode & 0x7F)


def enc_b(opcode, funct3, rs1, rs2, off):
    if off & 1:
        raise AsmError(f"branch offset must be even: {off}")
    chk_signed(off, 13, "branch offset")
    imm = off & 0x1FFF
    return (((imm >> 12) & 1) << 31) | (((imm >> 5) & 0x3F) << 25) | \
           ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | ((funct3 & 7) << 12) | \
           (((imm >> 1) & 0xF) << 8) | (((imm >> 11) & 1) << 7) | (opcode & 0x7F)


def enc_u(opcode, rd, hi20):
    return ((hi20 & 0xFFFFF) << 12) | ((rd & 0x1F) << 7) | (opcode & 0x7F)


def enc_j(opcode, rd, off):
    if off & 1:
        raise AsmError(f"jal offset must be even: {off}")
    chk_signed(off, 21, "jal offset")
    imm = off & 0x1FFFFF
    return (((imm >> 20) & 1) << 31) | (((imm >> 1) & 0x3FF) << 21) | \
           (((imm >> 11) & 1) << 20) | (((imm >> 12) & 0xFF) << 12) | \
           ((rd & 0x1F) << 7) | (opcode & 0x7F)


def enc_csr(funct3, csr, rs1, rd):
    return ((csr & 0xFFF) << 20) | ((rs1 & 0x1F) << 15) | \
           ((funct3 & 7) << 12) | ((rd & 0x1F) << 7) | 0x73


def encode_li(rd, imm):
    imm &= 0xFFFFFFFF
    s = imm - (1 << 32) if imm & 0x80000000 else imm
    if -2048 <= s <= 2047:
        return [enc_i(0x13, rd, 0, 0, s)]
    hi = ((imm + 0x800) >> 12) & 0xFFFFF
    lo = (imm - (hi << 12)) & 0xFFFFFFFF
    lo_s = lo - (1 << 32) if lo & 0x80000000 else lo
    if lo_s == 0:
        return [enc_u(0x37, rd, hi)]
    return [enc_u(0x37, rd, hi), enc_i(0x13, rd, 0, rd, lo_s)]


R_OPS = {
    "add": (0x00, 0), "sub": (0x20, 0), "sll": (0x00, 1), "slt": (0x00, 2),
    "sltu": (0x00, 3), "xor": (0x00, 4), "srl": (0x00, 5), "sra": (0x20, 5),
    "or": (0x00, 6), "and": (0x00, 7),
    "mul": (0x01, 0), "mulh": (0x01, 1), "mulhsu": (0x01, 2), "mulhu": (0x01, 3),
    "div": (0x01, 4), "divu": (0x01, 5), "rem": (0x01, 6), "remu": (0x01, 7),
}
I_OPS = {"addi": 0, "slti": 2, "sltiu": 3, "xori": 4, "ori": 6, "andi": 7}
SHIFT_I = {"slli": (1, False), "srli": (5, False), "srai": (5, True)}
B_OPS = {"beq": 0, "bne": 1, "blt": 4, "bge": 5, "bltu": 6, "bgeu": 7}


def parse_mem(tok, consts):
    m = re.fullmatch(r"([^()]*)\((\w+)\)", tok.strip())
    if not m:
        raise AsmError(f"bad memory operand '{tok}' (expected imm(rs1))")
    imm_s, r_s = m.group(1).strip(), m.group(2)
    imm = num(imm_s, consts) if imm_s else 0
    return imm, reg(r_s)


def target_offset(tok, pc, labels, consts):
    tok = tok.strip()
    if tok in labels:
        return labels[tok] - pc
    return num(tok, consts)


def size_one(mnem, ops, consts):
    if mnem == "la":
        return 2
    if mnem == "li":
        if len(ops) != 2:
            raise AsmError("li expects rd, imm")
        return len(encode_li(reg(ops[0]), num(ops[1], consts)))
    return 1


def encode_one(mnem, ops, pc, labels, consts):
    # ---- pseudo-instructions ----
    if mnem == "nop":
        return [enc_i(0x13, 0, 0, 0, 0)]
    if mnem == "mv":
        if len(ops) != 2: raise AsmError("mv expects rd, rs")
        return [enc_i(0x13, reg(ops[0]), 0, reg(ops[1]), 0)]
    if mnem == "not":
        if len(ops) != 2: raise AsmError("not expects rd, rs")
        return [enc_i(0x13, reg(ops[0]), 4, reg(ops[1]), -1)]
    if mnem == "neg":
        if len(ops) != 2: raise AsmError("neg expects rd, rs")
        return [enc_r(0x20, reg(ops[1]), 0, 0, reg(ops[0]), 0x33)]
    if mnem == "li":
        if len(ops) != 2: raise AsmError("li expects rd, imm")
        return encode_li(reg(ops[0]), num(ops[1], consts))
    if mnem == "j":
        if len(ops) != 1: raise AsmError("j expects target")
        return [enc_j(0x6F, 0, target_offset(ops[0], pc, labels, consts))]
    if mnem == "jr":
        if len(ops) != 1: raise AsmError("jr expects rs")
        return [enc_i(0x67, 0, 0, reg(ops[0]), 0)]
    if mnem == "ret":
        return [enc_i(0x67, 0, 0, 1, 0)]
    if mnem in ("beqz", "bnez", "bltz", "bgez", "blez", "bgtz"):
        if len(ops) != 2: raise AsmError(f"{mnem} expects rs, target")
        rs = reg(ops[0]); off = target_offset(ops[1], pc, labels, consts)
        table = {
            "beqz": (0, rs, 0), "bnez": (1, rs, 0),
            "bltz": (4, rs, 0), "bgez": (5, rs, 0),
            "blez": (5, 0, rs), "bgtz": (4, 0, rs),
        }
        f3, a, b = table[mnem]
        return [enc_b(0x63, f3, a, b, off)]

    # ---- R-type (RV32I + RV32M) ----
    if mnem in R_OPS:
        if len(ops) != 3: raise AsmError(f"{mnem} expects rd, rs1, rs2")
        f7, f3 = R_OPS[mnem]
        return [enc_r(f7, reg(ops[2]), reg(ops[1]), f3, reg(ops[0]), 0x33)]

    # ---- I-type ALU ----
    if mnem in I_OPS:
        if len(ops) != 3: raise AsmError(f"{mnem} expects rd, rs1, imm")
        imm = chk_signed(num(ops[2], consts), 12, "immediate")
        return [enc_i(0x13, reg(ops[0]), I_OPS[mnem], reg(ops[1]), imm)]

    if mnem in SHIFT_I:
        if len(ops) != 3: raise AsmError(f"{mnem} expects rd, rs1, shamt")
        f3, arith = SHIFT_I[mnem]
        sh = num(ops[2], consts)
        if not (0 <= sh <= 31):
            raise AsmError(f"shift amount out of range: {sh}")
        imm = (0x400 | sh) if arith else sh
        return [enc_i(0x13, reg(ops[0]), f3, reg(ops[1]), imm)]

    # ---- loads / stores ----
    if mnem == "lw":
        if len(ops) != 2: raise AsmError("lw expects rd, imm(rs1)")
        imm, rs1 = parse_mem(ops[1], consts)
        imm = chk_signed(imm, 12, "load offset")
        return [enc_i(0x03, reg(ops[0]), 2, rs1, imm)]
    if mnem == "sw":
        if len(ops) != 2: raise AsmError("sw expects rs2, imm(rs1)")
        imm, rs1 = parse_mem(ops[1], consts)
        imm = chk_signed(imm, 12, "store offset")
        return [enc_s(0x23, 2, rs1, reg(ops[0]), imm)]

    # ---- branches ----
    if mnem in B_OPS:
        if len(ops) != 3: raise AsmError(f"{mnem} expects rs1, rs2, target")
        off = target_offset(ops[2], pc, labels, consts)
        return [enc_b(0x63, B_OPS[mnem], reg(ops[0]), reg(ops[1]), off)]

    # ---- U-type ----
    if mnem in ("lui", "auipc"):
        if len(ops) != 2: raise AsmError(f"{mnem} expects rd, imm20")
        op = 0x37 if mnem == "lui" else 0x17
        return [enc_u(op, reg(ops[0]), num(ops[1], consts))]

    # ---- jumps ----
    if mnem == "jal":
        if len(ops) == 1:
            rd, tgt = 1, ops[0]
        elif len(ops) == 2:
            rd, tgt = reg(ops[0]), ops[1]
        else:
            raise AsmError("jal expects rd, target (or just target)")
        return [enc_j(0x6F, rd, target_offset(tgt, pc, labels, consts))]

    # ---- trap instructions ----
    if mnem == "ecall":
        if ops: raise AsmError("ecall takes no operands")
        return [0x00000073]
    if mnem == "ebreak":
        if ops: raise AsmError("ebreak takes no operands")
        return [0x00100073]
    if mnem == "mret":
        if ops: raise AsmError("mret takes no operands")
        return [0x30200073]

    # ---- la pseudo: PC-relative load-address (auipc + addi) ----
    if mnem == "la":
        if len(ops) != 2: raise AsmError("la expects rd, label")
        rd = reg(ops[0])
        if ops[1] not in labels:
            raise AsmError(f"la: label '{ops[1]}' not defined")
        off = labels[ops[1]] - pc
        hi = (off + 0x800) >> 12
        lo = off - (hi << 12)
        return [enc_u(0x17, rd, hi & 0xFFFFF),
                enc_i(0x13, rd, 0, rd, lo & 0xFFF)]

    if mnem == "jalr":
        if len(ops) == 2:
            rd = reg(ops[0]); imm, rs1 = parse_mem(ops[1], consts)
        elif len(ops) == 3:
            rd, rs1, imm = reg(ops[0]), reg(ops[1]), num(ops[2], consts)
        else:
            raise AsmError("jalr expects rd, imm(rs1) or rd, rs1, imm")
        imm = chk_signed(imm, 12, "jalr offset")
        return [enc_i(0x67, rd, 0, rs1, imm)]

    # ---- CSR instructions ----
    if mnem in ("csrrw", "csrrs", "csrrc"):
        if len(ops) != 3: raise AsmError(f"{mnem} expects rd, csr, rs")
        f3 = {"csrrw": 1, "csrrs": 2, "csrrc": 3}[mnem]
        return [enc_csr(f3, csr_addr(ops[1], consts), reg(ops[2]), reg(ops[0]))]

    if mnem in ("csrrwi", "csrrsi", "csrrci"):
        if len(ops) != 3: raise AsmError(f"{mnem} expects rd, csr, zimm")
        zimm = num(ops[2], consts)
        if not (0 <= zimm <= 31):
            raise AsmError(f"zimm must be 0..31: {zimm}")
        f3 = {"csrrwi": 5, "csrrsi": 6, "csrrci": 7}[mnem]
        return [enc_csr(f3, csr_addr(ops[1], consts), zimm, reg(ops[0]))]

    if mnem == "csrr":
        if len(ops) != 2: raise AsmError("csrr expects rd, csr")
        return [enc_csr(2, csr_addr(ops[1], consts), 0, reg(ops[0]))]
    if mnem == "csrw":
        if len(ops) != 2: raise AsmError("csrw expects csr, rs")
        return [enc_csr(1, csr_addr(ops[0], consts), reg(ops[1]), 0)]
    if mnem == "csrs":
        if len(ops) != 2: raise AsmError("csrs expects csr, rs")
        return [enc_csr(2, csr_addr(ops[0], consts), reg(ops[1]), 0)]
    if mnem == "csrc":
        if len(ops) != 2: raise AsmError("csrc expects csr, rs")
        return [enc_csr(3, csr_addr(ops[0], consts), reg(ops[1]), 0)]
    if mnem in ("csrwi", "csrsi", "csrci"):
        if len(ops) != 2: raise AsmError(f"{mnem} expects csr, zimm")
        zimm = num(ops[1], consts)
        if not (0 <= zimm <= 31):
            raise AsmError(f"zimm must be 0..31: {zimm}")
        f3 = {"csrwi": 5, "csrsi": 6, "csrci": 7}[mnem]
        return [enc_csr(f3, csr_addr(ops[0], consts), zimm, 0)]
    if mnem == "rdcycle":
        if len(ops) != 1: raise AsmError("rdcycle expects rd")
        return [enc_csr(2, 0xC00, 0, reg(ops[0]))]
    if mnem == "rdmcycle":
        if len(ops) != 1: raise AsmError("rdmcycle expects rd")
        return [enc_csr(2, 0xB00, 0, reg(ops[0]))]

    raise AsmError(f"unknown instruction '{mnem}'")


def parse_program(path):
    with open(path) as f:
        raw = f.read().splitlines()

    consts = {}
    for ln in raw:
        t = strip_comment(ln).strip()
        if not t:
            continue
        m = re.match(r"^([A-Za-z_]\w*)\s*=\s*(.+)$", t)
        if m:
            consts[m.group(1)] = num(m.group(2), consts)
            continue
        toks = tokenize(t)
        if toks and toks[0] == ".equ":
            if len(toks) != 3:
                raise AsmError(f".equ expects NAME, VALUE: '{t}'")
            consts[toks[1]] = num(toks[2], consts)

    items = []
    labels = {}
    pc = 0
    for lineno, ln in enumerate(raw, 1):
        t = strip_comment(ln).strip()
        if not t:
            continue
        if re.match(r"^([A-Za-z_]\w*)\s*=", t):
            continue
        toks = tokenize(t)
        if not toks:
            continue
        if toks[0] == ".equ":
            continue
        while toks and toks[0].endswith(":"):
            name = toks[0][:-1]
            if name in labels:
                raise AsmError(f"line {lineno}: duplicate label '{name}'")
            labels[name] = pc
            toks = toks[1:]
        if not toks:
            continue
        mnem, ops = toks[0], toks[1:]
        if mnem in (".text", ".data", ".globl", ".global"):
            continue
        if mnem == ".word":
            for opv in ops:
                items.append(("word", None, [opv], t, lineno))
                pc += 4
            continue
        if mnem.startswith("."):
            raise AsmError(f"line {lineno}: unknown directive {mnem}")
        try:
            size = size_one(mnem, ops, consts)
        except AsmError as e:
            raise AsmError(f"line {lineno}: {e}")
        items.append(("instr", mnem, ops, t, lineno))
        pc += 4 * size

    return items, labels, consts


def assemble(path):
    items, labels, consts = parse_program(path)
    words, listing = [], []
    for kind, mnem, ops, src, lineno in items:
        addr = len(words) * 4
        if kind == "word":
            w = num(ops[0], consts) & 0xFFFFFFFF
            words.append(w)
            listing.append((addr, w, src))
        else:
            try:
                ws = encode_one(mnem, ops, addr, labels, consts)
            except AsmError as e:
                raise AsmError(f"line {lineno}: {e}")
            for i, w in enumerate(ws):
                words.append(w & 0xFFFFFFFF)
            listing.append((addr, ws[0], src))
            for i in range(1, len(ws)):
                listing.append((addr + 4 * i, ws[i], "   (li high part)"))
    return words, listing, labels


def emit_sv(words, listing, path, memwords, module="imem"):
    if len(words) > memwords:
        raise AsmError(f"program has {len(words)} words, memory only {memwords}")
    idx_bits = (memwords - 1).bit_length() + 1  # e.g. 64 -> 7 (addr[7:2])
    src_by_addr = {a: s for a, _, s in listing}
    L = []
    L.append("`timescale 1ns/1ps")
    L.append("")
    L.append("// Generated by tools/asm.py - do not edit by hand")
    L.append(f"module {module} (")
    L.append("    input  logic [31:0] addr,")
    L.append("    output logic [31:0] instr")
    L.append(");")
    L.append("")
    L.append(f"    logic [31:0] mem [0:{memwords - 1}];")
    L.append(f"    assign instr = mem[addr[{idx_bits}:2]];")
    L.append("")
    L.append("    initial begin")
    for i, w in enumerate(words):
        src = src_by_addr.get(i * 4, "")
        L.append(f"        mem[{i}] = 32'h{w:08X};  // 0x{i * 4:02X}: {src}")
    L.append("    end")
    L.append("")
    L.append("endmodule")
    with open(path, "w") as f:
        f.write("\n".join(L) + "\n")


def main():
    ap = argparse.ArgumentParser(description="RV32IM + Zicsr assembler")
    ap.add_argument("input", help="assembly file (.s)")
    ap.add_argument("-o", "--sv", help="output SystemVerilog imem file")
    ap.add_argument("--hex", help="output .hex file (one 32-bit word per line)")
    ap.add_argument("--memwords", type=int, default=64)
    ap.add_argument("--module", default="imem")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args()

    try:
        words, listing, labels = assemble(args.input)
    except AsmError as e:
        print(f"asm: error: {e}", file=sys.stderr)
        sys.exit(1)

    if not args.quiet:
        print("addr     word      source")
        for a, w, s in listing:
            print(f"0x{a:04X}   {w:08X}  {s}")
        if labels:
            print("\nlabels:")
            for name, a in sorted(labels.items(), key=lambda kv: kv[1]):
                print(f"  0x{a:04X}  {name}")
        print(f"\n{len(words)} words assembled.")

    if args.sv:
        emit_sv(words, listing, args.sv, args.memwords, args.module)
        print(f"wrote {args.sv}")
    if args.hex:
        with open(args.hex, "w") as f:
            for w in words:
                f.write(f"{w:08X}\n")
        print(f"wrote {args.hex}")


if __name__ == "__main__":
    main()
