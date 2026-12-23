# RV32IM + Zicsr Pipelined CPU (SystemVerilog -> SKY130 GDSII)

A from-scratch RISC-V RV32I + RV32M + Zicsr processor written in synthesizable
SystemVerilog, with a single-cycle baseline, a 5-stage pipelined implementation,
memory-mapped UART TX/RX, a CSR file with 64-bit mcycle counter, trap handling
(ecall/ebreak/mret + mtvec/mepc/mcause/mstatus/mtval), a two-pass assembler,
full verification suite in Icarus Verilog, and a **complete physical design flow**
(Yosys -> SkyWater SKY130 -> OpenLane 2 / OpenROAD -> GDSII).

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
  (simulation only; stubbed for P&R -- see Timing notes)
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
| `rtl/muldiv.sv` | Combinational RV32M multiply/divide unit (simulation) |
| `rtl/csr_file.sv` | CSR file + 64-bit mcycle + trap CSRs |
| `rtl/dmem.sv` | 64 x 32-bit data memory |
| `rtl/imem.sv` | Generated instruction ROM (see Toolchain) |
| `rtl/cpu.sv` | Single-cycle RV32I CPU |
| `rtl/cpu_pipe.sv` | 5-stage pipelined RV32IM + Zicsr + traps + UART CPU |
| `syn/muldiv_stub.sv` | STA/P&R-only stub: muldiv returns 0 (shrinks area/timing) |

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

Generates `rtl/imem.sv` directly and prints a listing.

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

Total: ~107 individual checks passing.

### Waveform proof

GTKWave trace of the single-cycle branch loop (sum 1..10), showing dbg_x1 climbing to
0x37 (55), dbg_x2 counting to 0x0b (11), PC looping 0x0c -> 0x10 -> 0x14, and halt
asserting at 0x18:

![Branch loop waveform](docs/waveforms/branch_loop.PNG)

---

## Physical design (OpenLane 2 / sky130A)

The full flow was run in Docker via OpenLane 2.3.10 with the SkyWater 130 nm high-density
standard-cell library (`sky130_fd_sc_hd`, typical/max/min corners from the PDK).

Two runs were completed (config and results under `pnr/`):

| Run | Clock | Die area | Cells | DRC | LVS | Antenna |
|---|---|---|---:|---|---|---|
| `RUN_50MHz_typical_pass_ss_fail` | 20.0 ns (50 MHz) | 280,389 um^2 (0.280 mm^2) | 17,833 stdcells | 0 | unique | 35 nets / 40 pins |
| `RUN_33MHz_typical_pass_ss_fail` | 30.0 ns (33.3 MHz) | 280,389 um^2 (0.280 mm^2) | 29,237 stdcells | 0 | unique | 29 nets / 32 pins |

Key physical numbers (50 MHz run):
- Die: 524.185 x 534.905 um -> **0.280 mm^2**
- Core utilization ~65%
- Sequential cells: 2,885 flip-flops
- Routed wirelength: 515,718 um (~51.6 cm)
- Vias: 104,984 (all single-cut)
- Power (vectorless, tt 25C 1.80V, 50 MHz): 11.75 mW total
  (8.84 mW internal, 2.90 mW switching, 0.21 uW leakage)
- **DRC: 0 errors**
- **LVS: circuits match uniquely** (14,003 devices / 13,872 nets, layout vs schematic)
- Antenna: 35 nets / 40 pins flagged (270 diodes inserted; antenna fix incomplete)

### Timing results (post-route, with real wire parasitics)

Setup slack at 20 ns (50 MHz), per corner:

| Corner | Setup WNS | Hold WNS |
|---|---:|---:|
| `nom_tt_025C_1v80` (typical) | **+4.73 ns** | +0.33 ns |
| `nom_ff_n40C_1v95` (fast) | **+9.06 ns** | +0.12 ns |
| `nom_ss_100C_1v60` (slow) | **-5.76 ns** | +0.90 ns |

At 30 ns (33.3 MHz), same corners:

| Corner | Setup WNS |
|---|---:|
| tt | +12.06 ns |
| ff | +16.71 ns |
| ss | -1.17 ns |

**The honest conclusion**: 50 MHz closes at typical and fast corners. The slow corner
(100 C, 1.60 V) misses setup at both 20 ns and 30 ns, and needs about 32 ns (~31 MHz)
to close. Register-to-register worst slack at ss is -1.94 ns at 20 ns -- the
combinational EX path (`rs1_val_ex / rs2_val_ex -> forward muxes -> alu_a_sel mux
-> ALU -> EX/MEM`) is the bottleneck. OpenLane's resizer already upsized cells
(3,960 timing-repair buffers + 2,586 hold buffers) and could not close ss; the
path cannot be shrunk by resizing alone. Closing 50 MHz at ss would require a
deeper pipeline (split EX into EX1/EX2) or SRAM macros for regfile/dmem to
remove the 31:1 read-mux cone.

### M-extension stubbed for P&R

The real `rtl/muldiv.sv` implements 64x64 multipliers and a 32-bit combinational
divider in one cycle. It is functionally correct (verified in simulation) but its
gate count is ~40k cells and its combinational path dominates synthesis runtime
and area. For P&R, `syn/muldiv_stub.sv` (returns 0) is used instead. A multi-cycle
iterative divider/multiplier is the correct architecture and is on the roadmap.

The `muldiv` stub changes no RV32I/Zicsr/trap instruction; only the 8 M-extension
opcodes return 0 in the layout. Simulation still uses the full `muldiv`.

### Layout screenshot

![Layout (KLayout)](docs/figures/layout_klayout.webp)

The GDS (`pnr/runs/*/final/gds/cpu_pipe.gds`) is 35 MB and excluded from git
(see `.gitignore`); attach it as a GitHub Release asset if you want it public.

### How to reproduce the P&R

```bash
cd pnr
docker run --rm -it \
  -v "$HOME":"$HOME" \
  -v "$HOME/.volare":"$HOME/.volare" \
  -v "$(pwd)":/work \
  -e PDK_ROOT="$HOME/.volare" \
  -e PDK=sky130A \
  -w /work \
  ghcr.io/efabless/openlane2:2.3.10 \
  openlane config.json
```

`pnr/config.json` holds the final configuration (30 ns, diode strategy 4).
`pnr/runs/RUN_*/final/metrics.json` holds all the raw numbers quoted above.

---

## Yosys synthesis (single-cycle baseline, generic cells)

Synthesized with **Yosys 0.52** (`synth -top cpu; stat`) -- no PDK, pre-P&R check:

| Block | Cells | Flip-flops |
|---|---:|---:|
| `alu` | 1,461 | 0 |
| `decoder` | 283 | 0 |
| `regfile` | 3,069 | 992 (31 x 32) |
| `dmem` | 4,218 | 2,048 (64 x 32) |
| `imem` | 21 | 0 (constant-folded ROM) |
| `cpu` glue | 827 | 32 (PC) |
| **Total** | **9,874** | **3,072** |

CHECK pass: 0 problems.

---

## How to run (simulation)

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
├── syn/
│   ├── muldiv_stub.sv
│   ├── cpu_pipe_sky130.v
│   ├── cpu_pipe.sdc
│   ├── sta.tcl
│   ├── area.rpt
│   └── sta_report.txt
├── pnr/
│   ├── config.json
│   ├── src/             # copies of RTL + muldiv_stub for P&R
│   └── runs/
│       ├── RUN_50MHz_typical_pass_ss_fail/
│       └── RUN_33MHz_typical_pass_ss_fail/
├── sim/                 # build artifacts (ignored)
├── docs/
│   ├── waveforms/
│   │   └── branch_loop.png
│   └── figures/
│       └── layout_klayout.png
├── .gitignore
└── README.md
```

---

## Roadmap

- [ ] Iterative multi-cycle muldiv (removes the combinational divider; enables M in P&R)
- [ ] External interrupt + timer (`mip`/`mie`, MTI/MEI, trap cause `0x80000007`/`0x8000000B`)
- [ ] Real-baud UART TX/RX (16x oversampling, baud divider)
- [ ] Tiny direct-mapped instruction cache
- [ ] Static branch predictor (backward taken, forward not taken) + resolve in ID
- [ ] GPIO + small address-decoder bus (SoC-level)
- [ ] SRAM macros for regfile/dmem to close 50 MHz at slow corner
