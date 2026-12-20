# RV32IM + Zicsr Pipelined CPU (SystemVerilog)

A from-scratch RISC-V RV32I + RV32M + Zicsr processor written in synthesizable
SystemVerilog, with a single-cycle baseline, a 5-stage pipelined implementation,
memory-mapped UART TX/RX, a CSR file with 64-bit mcycle counter, trap handling
(ecall/ebreak/mret + mtvec/mepc/mcause/mstatus/mtval), a two-pass assembler,
and a full verification suite using Icarus Verilog.

No external IP cores. Every module is verified individually and then integrated.

---

## Architecture

### Variants
- Single-cycle core (`rtl/cpu.sv`) -- baseline RV32I datapath
- 5-stage pipelined core (`rtl/cpu_pipe.sv`) -- RV32IM + Zicsr + traps,
  forwarding, hazard detection, memory-mapped UART TX/RX, mcycle timer

### Pipeline stages
```
IF  -> imem fetch, PC update
ID  -> instruction decode, regfile read, WB->ID bypass
EX  -> forwarding muxes, ALU / MUL-DIV, CSR access, trap/branch/jump resolve
MEM -> dmem load/store, UART address decode (0xFFFF0000..0xFFFF0008)
WB  -> writeback mux, regfile write
```

### ISA support
- RV32I base integer: add/sub/and/or/xor/sll/srl/sra/slt/sltu, immediate
  variants, lui, auipc, lw, sw, beq/bne/blt/bge/bltu/bgeu, jal, jalr
- RV32M multiply/divide: mul, mulh, mulhsu, mulhu, div, divu, rem, remu
  (including divide-by-zero and signed-overflow spec edge cases)
- Zicsr: csrrw, csrrs, csrrc, csrrwi, csrrsi, csrrci
- Trap instructions: ecall, ebreak, mret

### CSRs implemented
| Address | CSR | Notes |
|---|---|---|
| 0xB00 / 0xB80 | mcycle / mcycleh | 64-bit cycle counter, rw |
| 0xC00 / 0xC80 | cycle / cycleh | read-only alias of mcycle |
| 0x301 | misa | reads 0x40001100 (RV32IM) |
| 0xF14 | mhartid | reads 0 |
| 0x300 | mstatus | MIE (bit 3), MPIE (bit 7), MPP (bits 12:11) |
| 0x305 | mtvec | trap handler base (4-byte aligned) |
| 0x341 | mepc | PC saved on trap (4-byte aligned) |
| 0x342 | mcause | 11 = ecall from M, 3 = ebreak |
| 0x343 | mtval | 0 (no bad-address reporting yet) |

### Trap entry / return
On `ecall` or `ebreak` in EX:
- `mepc   <= pc_ex`
- `mcause <= 11` (ecall) or `3` (ebreak)
- `mstatus`: MPIE <= MIE, MIE <= 0, MPP <= 3
- `PC <= mtvec`; IF/ID and ID/EX flushed (2-cycle penalty)

On `mret` in EX:
- `PC <= mepc`
- `mstatus`: MIE <= MPIE, MPIE <= 1, MPP <= 0
- IF/ID and ID/EX flushed

### Hazard handling (pipeline)
- RAW data forwarding: EX/MEM and MEM/WB -> ALU operands; store data forwarded
  in EX before entering MEM; CSR write data uses forwarded rs1 (fixes `la`+`csrw`)
- Load-use hazard: 1-cycle stall (PC + IF/ID frozen, bubble injected into ID/EX)
- WB->ID same-cycle read: bypass from wb_data into ID operands
- Control hazards: traps, branches, and jumps resolved in EX; IF/ID and ID/EX
  flushed (2-cycle penalty); bubbles clear all control signals to prevent
  ghost-branch / ghost-trap loops
- CSR access: read combinationally in EX, write at end of EX -> no extra hazard

### Memory & I/O
- Harvard architecture: separate imem (combinational ROM) and dmem (64 x 32-bit RAM)
- Memory-mapped UART at 0xFFFFxxxx:
  - 0xFFFF0000 write = TX byte
  - 0xFFFF0004 read  = RX data byte
  - 0xFFFF0008 read  = status (bit 0 = rx_valid)

---

## Module map

| File | Description |
|---|---|
| `rtl/alu.sv` | 32-bit ALU: 10 operations, zero flag |
| `rtl/regfile.sv` | 32 x 32-bit register file, x0 hardwired zero, debug aliases |
| `rtl/decoder.sv` | RV32I + RV32M + Zicsr + trap instruction decoder |
| `rtl/muldiv.sv` | Combinational RV32M multiply/divide unit |
| `rtl/csr_file.sv` | CSR file + 64-bit mcycle + trap CSRs |
| `rtl/dmem.sv` | 64 x 32-bit data memory |
| `rtl/imem.sv` | Generated instruction ROM (see Toolchain) |
| `rtl/cpu.sv` | Single-cycle RV32I CPU |
| `rtl/cpu_pipe.sv` | 5-stage pipelined RV32IM + Zicsr + traps + UART CPU |

---

## Toolchain

`tools/asm.py` -- minimal two-pass RV32IM + Zicsr assembler:
labels (forward/backward), `.equ`/`NAME = VALUE` constants, `.word`,
pseudo-ops (`nop, mv, li, la, j, jr, ret, not, neg, beqz, bnez, bltz, bgez,
blez, bgtz`), CSR instructions (`csrrw/s/c`, `csrrwi/si/ci`) + pseudos
(`csrr, csrw, csrs, csrc, csrwi, csrsi, csrci, rdcycle, rdmcycle`), trap
instructions (`ecall, ebreak, mret`), char literals (`'H'`, `'\n'`, `' '`),
ABI register names, CSR names (`cycle, mcycle, misa, mtvec, mepc, mcause,
mstatus, mtval, mhartid`), `#`/`//`/`;` comments. Quote-aware tokenizer.

`la rd, label` expands to PC-relative `auipc` + `addi` (2 words).

It generates `rtl/imem.sv` directly and prints a listing.

```bash
python3 tools/asm.py examples/sum1to10.s -o rtl/imem.sv --hex sum.hex
```

Examples in `examples/`:
- `sum1to10.s`  -- loop sum 1..10 -> x1 = 55
- `rv32m_test.s` -- mul/div/rem incl. negative
- `uart_hi.s`   -- prints "HI\n" to UART
- `fib_uart.s`  -- prints first 10 Fibonacci numbers to UART
- `uart_echo.s` -- reads RX and echoes to TX until newline
- `csr_test.s`  -- measures cycles of a 100-iteration loop via `cycle` CSR (expects 400)
- `trap_test.s` -- sets mtvec, ecall -> handler prints 'T', mepc += 4, mret -> main prints "D\n"

Only one module named `imem` may be compiled at a time; regenerate `rtl/imem.sv`
from the desired example before each simulation.

---

## Verification

All tests compile and run with Icarus Verilog 12 (`-g2012`).

| Testbench | Checks | What it proves |
|---|---:|---|
| `tb_alu.sv` | 13 | Arithmetic, logic, shifts (b[4:0] shamt), signed/unsigned compare |
| `tb_regfile.sv` | 5 | Dual read, synchronous write, x0 hardwired zero, we=0 suppression |
| `tb_decoder.sv` | 35 | All RV32I formats + immediates + is_m + is_csr detection |
| `tb_mem.sv` | 11 | imem program contents, dmem read/write isolation |
| `tb_cpu.sv` | 5 | Single-cycle CPU executes branch loop (x1=55) |
| `tb_cpu_pipe.sv` | 4 | Pipelined CPU executes branch loop (x1=55, halt_seen=1) |
| `tb_muldiv.sv` | 15 | RV32M unit tests incl. div-by-0 and -2^31 / -1 overflow |
| `tb_cpu_pipe_m.sv` | 7 | Pipelined RV32M program (7*3=21, -7/3=-2, -7%3=-1) |
| `tb_cpu_uart.sv` | 2 | Pipelined CPU prints "HI\n" via memory-mapped UART |
| `tb_cpu_fib.sv` | 2 | Pipelined CPU prints Fibonacci numbers via UART |
| `tb_cpu_uart_rx.sv` | 2 | CPU polls RX status, echoes "hello\n" to TX |
| `tb_cpu_csr.sv` | 2 | `cycle` CSR delta over a 100-iteration loop == 400 cycles |
| `tb_cpu_trap.sv` | 2 | `ecall` -> mtvec handler prints 'T', `mret` -> main prints "D\n" |

Total: ~102 individual checks passing.

### Waveform proof

GTKWave trace of the single-cycle branch loop (sum 1..10), showing dbg_x1 climbing to
0x37 (55), dbg_x2 counting to 0x0b (11), PC looping 0x0c -> 0x10 -> 0x14, and halt
asserting at 0x18:

![Branch loop waveform](docs/waveforms/branch_loop.png)

---

## Yosys synthesis (single-cycle baseline)

Synthesized with Yosys 0.52 (`synth -top cpu; stat`):

| Block | Cells | Flip-flops |
|---|---:|---:|
| `alu` | 1,461 | 0 |
| `decoder` | 283 | 0 |
| `regfile` | 3,069 | 992 (31 x 32) |
| `dmem` | 4,218 | 2,048 (64 x 32) |
| `imem` | 21 | 0 (constant-folded ROM) |
| `cpu` glue | 827 | 32 (PC) |
| **Total** | **9,874** | **3,072** |

CHECK pass: 0 problems. Dominant cell type is $_MUX_ (4,412), expected for the
31:1 regfile read muxes and 64:1 dmem read mux.

---

## How to run

Requires `iverilog` and `vvp` (Icarus Verilog 12+) and `python3`.

> NOTE: `cpu_pipe.sv` instantiates `csr_file` and `muldiv`, so every pipeline
> compile command must include `../rtl/csr_file.sv` and `../rtl/muldiv.sv`.

```bash
cd sim

# ALU
iverilog -g2012 -o alu.out ../rtl/alu.sv ../tb/tb_alu.sv && vvp alu.out

# Regfile
iverilog -g2012 -o rf.out ../rtl/regfile.sv ../tb/tb_regfile.sv && vvp rf.out

# Decoder (RV32I + M + CSR + trap)
iverilog -g2012 -o dec.out ../rtl/decoder.sv ../tb/tb_decoder.sv && vvp dec.out

# Memory (uses examples/sum1to10.s)
cd .. && python3 tools/asm.py examples/sum1to10.s -o rtl/imem.sv && cd sim
iverilog -g2012 -o mem.out ../rtl/imem.sv ../rtl/dmem.sv ../tb/tb_mem.sv && vvp mem.out

# Single-cycle CPU (branch loop)
iverilog -g2012 -o cpu.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/cpu.sv ../tb/tb_cpu.sv && vvp cpu.out

# 5-stage pipeline (branch loop)
iverilog -g2012 -o cpu_pipe.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_pipe.sv && vvp cpu_pipe.out

# RV32M unit test
iverilog -g2012 -o md.out ../rtl/muldiv.sv ../tb/tb_muldiv.sv && vvp md.out

# Pipelined RV32M program
cd .. && python3 tools/asm.py examples/rv32m_test.s -o rtl/imem.sv && cd sim
iverilog -g2012 -o cpu_pipe_m.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_pipe_m.sv && vvp cpu_pipe_m.out

# UART TX demo ("HI\n")
cd .. && python3 tools/asm.py examples/uart_hi.s -o rtl/imem.sv && cd sim
iverilog -g2012 -o cpu_uart.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_uart.sv && vvp cpu_uart.out

# Fibonacci over UART
cd .. && python3 tools/asm.py examples/fib_uart.s -o rtl/imem.sv && cd sim
iverilog -g2012 -o cpu_fib.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_fib.sv && vvp cpu_fib.out

# UART RX echo ("hello\n")
cd .. && python3 tools/asm.py examples/uart_echo.s -o rtl/imem.sv && cd sim
iverilog -g2012 -o cpu_uart_rx.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_uart_rx.sv && vvp cpu_uart_rx.out

# CSR / mcycle delta test (expects 400 cycles)
cd .. && python3 tools/asm.py examples/csr_test.s -o rtl/imem.sv && cd sim
iverilog -g2012 -o cpu_csr.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_csr.sv && vvp cpu_csr.out

# Trap test (ecall -> handler prints 'T', mret -> main prints "D\n")
cd .. && python3 tools/asm.py examples/trap_test.s -o rtl/imem.sv && cd sim
iverilog -g2012 -o cpu_trap.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_trap.sv && vvp cpu_trap.out
```

### Waveforms
Each CPU testbench writes a .vcd file (cpu.vcd, cpu_pipe.vcd, cpu_pipe_m.vcd,
cpu_uart.vcd, cpu_fib.vcd, cpu_uart_rx.vcd, cpu_csr.vcd, cpu_trap.vcd).
Open in GTKWave:

```bash
gtkwave cpu_pipe.vcd
```

---

## Repository layout

```
riscv-core/
├── rtl/
│   ├── alu.sv
│   ├── regfile.sv
│   ├── decoder.sv
│   ├── muldiv.sv
│   ├── csr_file.sv
│   ├── dmem.sv
│   ├── imem.sv          # generated by tools/asm.py
│   ├── cpu.sv           # single-cycle RV32I
│   └── cpu_pipe.sv      # 5-stage pipelined RV32IM + Zicsr + traps + UART
├── tb/
│   ├── tb_alu.sv
│   ├── tb_regfile.sv
│   ├── tb_decoder.sv
│   ├── tb_mem.sv
│   ├── tb_cpu.sv
│   ├── tb_cpu_pipe.sv
│   ├── tb_cpu_pipe_m.sv
│   ├── tb_muldiv.sv
│   ├── tb_cpu_uart.sv
│   ├── tb_cpu_fib.sv
│   ├── tb_cpu_uart_rx.sv
│   ├── tb_cpu_csr.sv
│   └── tb_cpu_trap.sv
├── tools/
│   └── asm.py
├── examples/
│   ├── sum1to10.s
│   ├── rv32m_test.s
│   ├── uart_hi.s
│   ├── fib_uart.s
│   ├── uart_echo.s
│   ├── csr_test.s
│   └── trap_test.s
├── sim/                 # build artifacts (ignored)
├── docs/
│   └── waveforms/
│       └── branch_loop.png
├── .gitignore
└── README.md
```

---

## Next steps / roadmap

- [ ] External interrupt input (mip/mie, mret restores state)
- [ ] Tiny direct-mapped instruction cache
- [ ] Static branch predictor (not-taken / backward-taken)
- [ ] Synthesize + place & route with SkyWater SKY130 + OpenROAD
