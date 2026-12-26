#!/usr/bin/env python3
"""
Differential fuzzer for RV32IM CPU.
"""
import argparse
import os
import random
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FUZZ = os.path.join(ROOT, 'fuzz')
RTL = os.path.join(ROOT, 'rtl')
SIM = os.path.join(ROOT, 'sim')

sys.path.insert(0, FUZZ)
from golden import RV32
from gen import gen_program


def compile_once():
    out = os.path.join(SIM, 'fuzz.out')
    srcs = [
        os.path.join(RTL, 'alu.sv'),
        os.path.join(RTL, 'regfile.sv'),
        os.path.join(RTL, 'decoder.sv'),
        os.path.join(RTL, 'muldiv.sv'),
        os.path.join(RTL, 'csr_file.sv'),
        os.path.join(RTL, 'dmem.sv'),
        os.path.join(RTL, 'cpu_pipe.sv'),
        os.path.join(FUZZ, 'imem_fuzz.sv'),
        os.path.join(FUZZ, 'tb_fuzz.sv'),
    ]
    subprocess.run(['iverilog', '-g2012', '-o', out] + srcs,
                   check=True, cwd=SIM)


def run_rtl(words):
    hex_path = os.path.join(SIM, 'fuzz_test.hex')
    with open(hex_path, 'w') as f:
        for w in words:
            f.write(f'{w:08X}\n')
    result = subprocess.run(['vvp', 'fuzz.out'], cwd=SIM,
                            capture_output=True, text=True, timeout=60)
    out = result.stdout
    if 'TIMEOUT' in out:
        return None
    regs = {}
    mem = {}
    for m in re.finditer(r'REG x(\d+) = ([0-9a-fA-F]+)', out):
        regs[int(m.group(1))] = int(m.group(2), 16)
    for m in re.finditer(r'MEM (\d+) = ([0-9a-fA-F]+)', out):
        mem[int(m.group(1))] = int(m.group(2), 16)
    return regs, mem


def compare(rtl_regs, rtl_mem, golden):
    mismatches = []
    for i in range(1, 32):
        if i not in rtl_regs:
            mismatches.append(f'x{i}: RTL=X golden={golden.x[i]:08x}')
            continue
        rv = rtl_regs[i]
        gv = golden.x[i]
        if rv != gv:
            mismatches.append(f'x{i}: RTL={rv:08x} golden={gv:08x}')
    for i in range(64):
        if not golden.dmem_written[i]:
            continue
        if i not in rtl_mem:
            mismatches.append(f'mem[{i}]: RTL=X golden={golden.mem[i]:08x}')
            continue
        rv = rtl_mem[i]
        gv = golden.mem[i]
        if rv != gv:
            mismatches.append(f'mem[{i}]: RTL={rv:08x} golden={gv:08x}')
    return mismatches


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--iters', type=int, default=50)
    ap.add_argument('--no-compile', action='store_true')
    args = ap.parse_args()

    if not args.no_compile:
        compile_once()
        print('Compiled sim/fuzz.out')

    rng = random.Random(args.seed)
    fail_dir = os.path.join(FUZZ, 'tests')
    os.makedirs(fail_dir, exist_ok=True)

    passed = 0
    timeouts = 0
    mismatches_count = 0

    agg_opcodes = {}
    agg_edges = {}
    agg_reg_writes = {}

    for it in range(args.iters):
        asm_text, seed_i = gen_program(rng)
        asm_path = os.path.join(fail_dir, 'latest.s')
        with open(asm_path, 'w') as f:
            f.write(asm_text)

        hex_path = os.path.join(fail_dir, 'latest.hex')
        subprocess.run([
            'python3', os.path.join(ROOT, 'tools', 'asm.py'),
            asm_path, '--hex', hex_path, '--quiet'
        ], check=True)

        with open(hex_path) as f:
            words = [int(l.strip(), 16) for l in f if l.strip()]

        rtl_result = run_rtl(words)
        if rtl_result is None:
            print(f'[{it}] seed {seed_i}: TIMEOUT (skipped)')
            timeouts += 1
            continue
        rtl_regs, rtl_mem = rtl_result

        golden = RV32(words)
        golden.run(max_instructions=10000)

        for k, v in golden.cov_opcodes.items():
            agg_opcodes[k] = agg_opcodes.get(k, 0) + v
        for k, v in golden.cov_edges.items():
            agg_edges[k] = agg_edges.get(k, 0) + v
        for k, v in golden.cov_reg_writes.items():
            agg_reg_writes[k] = agg_reg_writes.get(k, 0) + v

        mismatches = compare(rtl_regs, rtl_mem, golden)
        if mismatches:
            mismatches_count += 1
            print(f'[{it}] seed {seed_i}: MISMATCH ({len(mismatches)} diffs)')
            for m in mismatches[:20]:
                print(f'  {m}')
            fail_asm = os.path.join(fail_dir, f'FAIL_seed{seed_i}.s')
            with open(fail_asm, 'w') as f:
                f.write(asm_text)
            print(f'Saved failing test: {fail_asm}')
            return 1
        else:
            print(f'[{it}] seed {seed_i}: OK')
            passed += 1

    print(f'\nSummary: {passed} passed, {timeouts} timeouts, {mismatches_count} mismatches (out of {args.iters})')

    print('\n=== Coverage summary ===')
    expected = [
        ('LUI', 0x37, 0, 0), ('AUIPC', 0x17, 0, 0),
        ('JAL', 0x6F, 0, 0), ('JALR', 0x67, 0, 0),
        ('BEQ', 0x63, 0, 0), ('BNE', 0x63, 1, 0), ('BLT', 0x63, 4, 0),
        ('BGE', 0x63, 5, 0), ('BLTU', 0x63, 6, 0), ('BGEU', 0x63, 7, 0),
        ('LW', 0x03, 2, 0), ('SW', 0x23, 2, 0),
        ('ADDI', 0x13, 0, 0), ('SLTI', 0x13, 2, 0), ('SLTIU', 0x13, 3, 0),
        ('XORI', 0x13, 4, 0), ('ORI', 0x13, 6, 0), ('ANDI', 0x13, 7, 0),
        ('SLLI', 0x13, 1, 0), ('SRLI', 0x13, 5, 0), ('SRAI', 0x13, 5, 1),
        ('ADD', 0x33, 0, 0), ('SUB', 0x33, 0, 0x20),
        ('SLL', 0x33, 1, 0), ('SLT', 0x33, 2, 0), ('SLTU', 0x33, 3, 0),
        ('XOR', 0x33, 4, 0), ('SRL', 0x33, 5, 0), ('SRA', 0x33, 5, 0x20),
        ('OR', 0x33, 6, 0), ('AND', 0x33, 7, 0),
        ('MUL', 0x33, 0, 0x01), ('MULH', 0x33, 1, 0x01),
        ('MULHSU', 0x33, 2, 0x01), ('MULHU', 0x33, 3, 0x01),
        ('DIV', 0x33, 4, 0x01), ('DIVU', 0x33, 5, 0x01),
        ('REM', 0x33, 6, 0x01), ('REMU', 0x33, 7, 0x01),
    ]
    hit = 0
    missed = []
    for name, opc, f3, f7 in expected:
        if (opc, f3, f7) in agg_opcodes:
            hit += 1
        else:
            missed.append(name)
    print(f'Instruction coverage: {hit}/{len(expected)} ({100.0*hit/len(expected):.1f}%)')
    if missed:
        print(f'  MISSED: {", ".join(missed)}')
    print()
    print('Edge cases:')
    for k in sorted(agg_edges):
        print(f'  {k}: {agg_edges[k]}')
    print()
    print(f'Registers written: {len(agg_reg_writes)}/31')

    return 0 if passed == args.iters else 1


if __name__ == '__main__':
    sys.exit(main())
