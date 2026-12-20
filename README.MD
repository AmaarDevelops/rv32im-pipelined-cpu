# RV32IM Pipelined CPU (SystemVerilog)

A from-scratch RISC-V RV32I + RV32M processor written in synthesizable SystemVerilog, with both a single-cycle baseline and a 5-stage pipelined implementation, memory-mapped UART I/O, and a full standalone verification suite using Icarus Verilog.

No external IP cores. No training data. Every module is verified individually and then integrated.

---

## Architecture

### Variants
- **Single-cycle core** (`rtl/cpu.sv`) — baseline RV32I datapath
- **5-stage pipelined core** (`rtl/cpu_pipe.sv`) — RV32IM with forwarding, hazard detection, and memory-mapped UART

### Pipeline stages
```
IF  →  imem fetch, PC update
ID  →  instruction decode, regfile read, WB→ID bypass
EX  →  forwarding muxes, ALU / MUL-DIV, branch & jump resolve
MEM →  dmem load/store, UART address decode (0xFFFF0000)
WB  →  writeback mux, regfile write
```

### ISA support
- **RV32I base integer**: `add/sub/and/or/xor/sll/srl/sra/slt/sltu`, immediate variants, `lui`, `auipc`, `lw`, `sw`, `beq/bne/blt/bge/bltu/bgeu`, `jal`, `jalr`
- **RV32M multiply/divide**: `mul`, `mulh`, `mulhsu`, `mulhu`, `div`, `divu`, `rem`, `remu` (including divide-by-zero and signed-overflow spec edge cases)

### Hazard handling (pipeline)
- **RAW data forwarding**: EX/MEM and MEM/WB → ALU operands; store data forwarded in EX before entering MEM
- **Load-use hazard**: 1-cycle stall (PC + IF/ID frozen, bubble injected into ID/EX)
- **WB→ID same-cycle read**: bypass from `wb_data` into ID operands
- **Control hazards**: branches/jumps resolved in EX; IF/ID and ID/EX flushed (2-cycle penalty); bubbles clear *all* control signals to prevent ghost-branch loops

### Memory & I/O
- **Harvard architecture**: separate `imem` (combinational ROM) and `dmem` (64×32-bit RAM)
- **Memory-mapped UART TX**: stores to `0xFFFFxxxx` emit bytes on `uart_we` / `uart_wdata[7:0]`

---

## Module map

| File | Description |
|---|---|
| `rtl/alu.sv` | 32-bit ALU: 10 operations, zero flag |
| `rtl/regfile.sv` | 32 × 32-bit register file, `x0` hardwired zero, debug aliases |
| `rtl/decoder.sv` | RV32I + RV32M instruction decoder |
| `rtl/muldiv.sv` | Combinational RV32M multiply/divide unit |
| `rtl/imem.sv` | Instruction ROM — branch loop program (sum 1..10) |
| `rtl/imem_m.sv` | Instruction ROM — RV32M test program |
| `rtl/imem_uart.sv` | Instruction ROM — UART `"HI\n"` program |
| `rtl/dmem.sv` | 64 × 32-bit data memory |
| `rtl/uart_tx.sv` | Registered UART TX output stage |
| `rtl/cpu.sv` | Single-cycle RV32I CPU |
| `rtl/cpu_pipe.sv` | 5-stage pipelined RV32IM + UART CPU |

---

## Verification

All tests compile and run with **Icarus Verilog 12** (`-g2012`).

| Testbench | Checks | What it proves |
|---|---:|---|
| `tb_alu.sv` | 13 | Arithmetic, logic, shifts (incl. `b[4:0]` shamt), signed/unsigned compare |
| `tb_regfile.sv` | 5 | Dual read, synchronous write, `x0` hardwired zero, `we=0` suppression |
| `tb_decoder.sv` | 31 | All RV32I formats + immediates + `is_m` detection for RV32M |
| `tb_mem.sv` | 11 | `imem` program contents, `dmem` read/write isolation |
| `tb_cpu.sv` | 5 | Single-cycle CPU executes branch loop (`x1=55`) |
| `tb_cpu_pipe.sv` | 4 | Pipelined CPU executes branch loop (`x1=55`, `halt_seen=1`) |
| `tb_muldiv.sv` | 15 | RV32M unit tests incl. div-by-0 and `-2^31 / -1` overflow |
| `tb_cpu_pipe_m.sv` | 7 | Pipelined RV32M program (`7*3=21`, `-7/3=-2`, `-7%3=-1`) |
| `tb_cpu_uart.sv` | 2 | Pipelined CPU prints `HI\n` via memory-mapped UART |

**Total: ~93 individual checks passing.**

### Waveform proof

GTKWave trace of the single-cycle branch loop (`sum 1..10`), showing `dbg_x1` climbing to `0x37` (55), `dbg_x2` counting to `0x0b` (11), PC looping `0x0c → 0x10 → 0x14`, and `halt` asserting at `0x18`:

![Branch loop waveform](docs/waveforms/branch_loop.PNG)

---

## Yosys synthesis (single-cycle baseline)

Synthesized with **Yosys 0.52** (`synth -top cpu; stat`):

| Block | Cells | Flip-flops |
|---|---:|---:|
| `alu` | 1,461 | 0 |
| `decoder` | 283 | 0 |
| `regfile` | 3,069 | 992 (31 × 32) |
| `dmem` | 4,218 | 2,048 (64 × 32) |
| `imem` | 21 | 0 (constant-folded ROM) |
| `cpu` glue | 827 | 32 (PC) |
| **Total** | **9,874** | **3,072** |

`CHECK` pass: **0 problems**. Dominant cell type is `$_MUX_` (4,412), expected for the 31:1 regfile read muxes and 64:1 dmem read mux.

---

## How to run

Requires `iverilog` and `vvp` (Icarus Verilog 12+).

```bash
cd sim

# ALU
iverilog -g2012 -o alu.out ../rtl/alu.sv ../tb/tb_alu.sv && vvp alu.out

# Regfile
iverilog -g2012 -o rf.out ../rtl/regfile.sv ../tb/tb_regfile.sv && vvp rf.out

# Decoder (RV32I + M)
iverilog -g2012 -o dec.out ../rtl/decoder.sv ../tb/tb_decoder.sv && vvp dec.out

# Memory
iverilog -g2012 -o mem.out ../rtl/imem.sv ../rtl/dmem.sv ../tb/tb_mem.sv && vvp mem.out

# Single-cycle CPU (branch loop)
iverilog -g2012 -o cpu.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/cpu.sv ../tb/tb_cpu.sv && vvp cpu.out

# 5-stage pipeline (branch loop)
iverilog -g2012 -o cpu_pipe.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_pipe.sv && vvp cpu_pipe.out

# RV32M unit test
iverilog -g2012 -o md.out ../rtl/muldiv.sv ../tb/tb_muldiv.sv && vvp md.out

# Pipelined RV32M program
iverilog -g2012 -o cpu_pipe_m.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/imem_m.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_pipe.sv && vvp cpu_pipe_m.out

# UART demo
iverilog -g2012 -o cpu_uart.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/imem_uart.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_uart.sv && vvp cpu_uart.out
```

> Note: `imem.sv`, `imem_m.sv`, and `imem_uart.sv` all define `module imem` — compile only **one** per simulation.

### Waveforms
Each CPU testbench writes a `.vcd` file (`cpu.vcd`, `cpu_pipe.vcd`, `cpu_pipe_m.vcd`, `cpu_uart.vcd`). Open in GTKWave:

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
│   ├── imem.sv          # branch loop program
│   ├── imem_m.sv        # RV32M program
│   ├── imem_uart.sv     # UART "HI\n" program
│   ├── dmem.sv
│   ├── uart_tx.sv
│   ├── cpu.sv           # single-cycle RV32I
│   └── cpu_pipe.sv      # 5-stage pipelined RV32IM + UART
├── tb/
│   ├── tb_alu.sv
│   ├── tb_regfile.sv
│   ├── tb_decoder.sv
│   ├── tb_mem.sv
│   ├── tb_cpu.sv
│   ├── tb_cpu_pipe.sv
│   ├── tb_muldiv.sv
│   └── tb_cpu_uart.sv
├── sim/                 # build artifacts (ignored)
├── docs/
│   └── waveforms/
│       └── branch_loop.png
└── README.md
```

---

## Next steps / roadmap

- [ ] CSR registers + `mcycle` timer
- [ ] Simple assembler / hex loader to run arbitrary `.s` programs
- [ ] UART RX (interrupt or polled input)
- [ ] Tiny direct-mapped instruction cache
- [ ] Static branch predictor (not-taken / backward-taken)
- [ ] Synthesize + place & route with SkyWater SKY130 + OpenROAD
