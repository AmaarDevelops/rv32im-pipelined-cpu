RV32IM + Zicsr Pipelined CPU (SystemVerilog -> SKY130 GDSII)

A from-scratch RISC-V RV32I + RV32M + Zicsr processor written in synthesizable
SystemVerilog: 5-stage pipelined, verified with hand-written testbenches,
attacked with a differential fuzzer, and taken all the way through synthesis,
place & route, DRC/LVS, and GDSII layout on SkyWater 130 nm via OpenLane 2.

No external IP cores. Every module verified individually, then integrated,
then fuzzed for the corner cases the tests missed.

--------------------------------------------------------------------------------
Architecture
--------------------------------------------------------------------------------

Pipeline stages:
  IF  -> imem fetch, PC update
  ID  -> instruction decode, regfile read, WB->ID bypass
  EX  -> forwarding muxes, ALU / MUL-DIV, CSR access, trap/branch/jump resolve
  MEM -> dmem load/store, UART address decode (0xFFFF0000..0xFFFF000F)
  WB  -> writeback mux, regfile write

ISA support:
  - RV32I base integer: add/sub/and/or/xor/sll/srl/sra/slt/sltu + immediates,
    lui, auipc, lw, sw, beq/bne/blt/bge/bltu/bgeu, jal, jalr
  - RV32M multiply/divide: mul, mulh, mulhsu, mulhu, div, divu, rem, remu
    (simulation only; stubbed for P&R -- see Timing notes)
  - Zicsr: csrrw/s/c, csrrwi/si/ci
  - Trap instructions: ecall, ebreak, mret

CSRs implemented:
  Address | CSR            | Notes
  --------|----------------|-----------------------------------------------
  0xB00   | mcycle         | 64-bit cycle counter (low), rw
  0xB80   | mcycleh        | 64-bit cycle counter (high), rw
  0xC00   | cycle          | read-only alias of mcycle
  0xC80   | cycleh         | read-only alias of mcycleh
  0x301   | misa           | reads 0x40001100 (RV32IM)
  0xF14   | mhartid        | reads 0
  0x300   | mstatus        | MIE (bit 3), MPIE (bit 7), MPP (bits 12:11)
  0x305   | mtvec          | trap handler base (4-byte aligned)
  0x341   | mepc           | PC saved on trap (4-byte aligned)
  0x342   | mcause         | 11 = ecall from M, 3 = ebreak
  0x343   | mtval          | 0

Trap entry / return:
  - ecall/ebreak in EX: mepc <= pc_ex, mcause <= 11 or 3,
    mstatus (MPIE <= MIE, MIE <= 0, MPP <= 3), PC <= mtvec,
    flush IF/ID + ID/EX (2-cycle penalty).
  - mret in EX: PC <= mepc, mstatus (MIE <= MPIE, MPIE <= 1, MPP <= 0), flush.

Hazard handling:
  - RAW forwarding (EX/MEM, MEM/WB -> ALU; store data forwarded in EX;
    CSR write data uses forwarded rs1)
  - Load-use stall (1 cycle)
  - WB->ID same-cycle read bypass
  - Branch/jump/trap resolve in EX, flush IF/ID + ID/EX (2-cycle penalty)
  - CSR access: read+write combinationally in EX

Memory & I/O:
  - Harvard architecture: separate imem (combinational ROM) and dmem (64 x 32-bit)
  - Memory-mapped UART at 0xFFFF0000..0xFFFF000F:
      write 0xFFFF0000 = TX byte
      read  0xFFFF0004 = RX data byte
      read  0xFFFF0008 = status (bit 0 = rx_valid)

--------------------------------------------------------------------------------
Module map
--------------------------------------------------------------------------------

  File               | Description
  -------------------|----------------------------------------------------------
  rtl/alu.sv         | 32-bit ALU: 10 operations, zero flag
  rtl/regfile.sv     | 32 x 32-bit register file, x0 hardwired zero
  rtl/decoder.sv     | RV32I + RV32M + Zicsr + trap instruction decoder
  rtl/muldiv.sv      | Combinational RV32M multiply/divide (simulation)
  rtl/csr_file.sv    | CSR file + 64-bit mcycle + trap CSRs
  rtl/dmem.sv        | 64 x 32-bit data memory
  rtl/imem.sv        | Generated instruction ROM (see Toolchain)
  rtl/cpu.sv         | Single-cycle RV32I CPU
  rtl/cpu_pipe.sv    | 5-stage pipelined RV32IM + Zicsr + traps + UART
  syn/muldiv_stub.sv | STA/P&R-only stub: muldiv returns 0

--------------------------------------------------------------------------------
Toolchain
--------------------------------------------------------------------------------

tools/asm.py -- two-pass RV32IM + Zicsr assembler:
  - Labels, .equ / NAME=VALUE, .word
  - Pseudo-ops: nop, mv, li, la, j, jr, ret, not, neg, beqz, bnez, bltz,
    bgez, blez, bgtz
  - CSR instructions + pseudos: csrr, csrw, csrs, csrc, csrwi, csrsi, csrci,
    rdcycle, rdmcycle
  - Trap instructions: ecall, ebreak, mret
  - Char literals ('H', '\n', ' '), ABI register names, CSR names,
    comments (#, //, ;), quote-aware tokenizer.

Usage:
  python3 tools/asm.py examples/sum1to10.s -o rtl/imem.sv --hex sum.hex

Examples:
  sum1to10.s, rv32m_test.s, uart_hi.s, fib_uart.s, uart_echo.s,
  csr_test.s, trap_test.s

--------------------------------------------------------------------------------
Verification -- hand-written testbenches
--------------------------------------------------------------------------------

All tests run with Icarus Verilog 12 (-g2012).

  Testbench          | Checks | What it proves
  -------------------|--------|----------------------------------------------
  tb_alu.sv          | 13     | Arithmetic, logic, shifts, signed/unsigned compare
  tb_regfile.sv      | 5      | Dual read, synchronous write, x0 hardwired zero
  tb_decoder.sv      | 35     | All RV32I formats + immediates + is_m + is_csr
  tb_mem.sv          | 11     | imem program contents, dmem read/write isolation
  tb_cpu.sv          | 5      | Single-cycle CPU executes branch loop (x1=55)
  tb_cpu_pipe.sv     | 4      | Pipelined CPU executes branch loop (x1=55, halt_seen=1)
  tb_muldiv.sv       | 15     | RV32M unit tests incl. div-by-0 and -2^31 / -1 overflow
  tb_cpu_pipe_m.sv   | 7      | Pipelined RV32M program
  tb_cpu_uart.sv     | 2      | Pipelined CPU prints "HI\n" via memory-mapped UART
  tb_cpu_fib.sv      | 2      | Pipelined CPU prints Fibonacci numbers via UART
  tb_cpu_uart_rx.sv  | 2      | CPU polls RX status, echoes "hello\n" to TX
  tb_cpu_csr.sv      | 2      | cycle CSR delta over a 100-iteration loop == 400 cycles
  tb_cpu_trap.sv     | 2      | ecall -> mtvec handler prints 'T', mret -> main prints "D\n"

Total: ~107 individual checks passing.

--------------------------------------------------------------------------------
Differential fuzzer
--------------------------------------------------------------------------------

The hand-written testbenches only check what the author thought to test. The
fuzzer generates random RV32IM programs and checks the RTL against a Python
golden model of the ISA.

How it works:
  fuzz/golden.py     Python architectural simulator (no pipeline -- pure ISA)
  fuzz/gen.py        Random RV32IM program generator (~135 words per program)
  fuzz/run_diff.py   Driver: gen -> asm -> RTL -> golden -> compare state
  fuzz/imem_fuzz.sv  512-word instruction memory, $readmemh at runtime
  fuzz/tb_fuzz.sv    Testbench that dumps final registers + dmem + WB/SW traces
  fuzz/wb_dump.py    Writeback trace dumper (debugging tool)

For each test, run_diff.py:
  1. Generates a program (prologue initializes 31 regs + zeros 64 dmem words,
     then 25 random instructions, then jal x0, 0 halt)
  2. Assembles it to hex, writes sim/fuzz_test.hex
  3. Runs RTL (vvp sim/fuzz.out) -- compiled once, no recompile per test
  4. Runs golden model
  5. Compares all 31 registers + all 64 dmem words (only words golden wrote)
  6. On mismatch: saves the program as fuzz/tests/FAIL_seed<seed>.s

Results (200 random programs, seed 1):
  - 200 passed, 0 timeouts, 0 mismatches
  - 39/39 instruction coverage (every RV32IM opcode exercised)
  - Edge cases exercised: branch_taken 281, branch_not_taken 302, jal 747,
    jalr 553, div0 5, rem0 3, sra_neg 81
  - 31/31 registers written

Bug found and fixed:
  The fuzzer found a real bug that 107 hand-written checks missed:
  rtl/cpu_pipe.sv had is_uart_mem = (alu_result_ex_mem[31:16] == 16'hFFFF).
  That treated any address with 0xFFFF in the top 16 bits as UART --
  including legitimate dmem stores whose effective address wrapped to
  0xFFFFxxxx (e.g. sw x2, -220(x20) with x20 = 96 -> addr 0xFFFFFF84).
  Those stores were silently dropped.
  Fixed to alu_result_ex_mem[31:4] == 28'hFFFF000, which narrows to the four
  UART words at 0xFFFF0000..0xFFFF000F. Regression test saved as
  fuzz/tests/FAIL_seed577090037.s.

Known coverage gaps:
  - div_overflow (-2^31 / -1) and rem_overflow: not exercised. The random
    prologue values are in [-100, 100], so the generator can't naturally produce
    -2^31. Would need adversarial value injection.
  - Generator only emits forward branches/jumps (offset +8) -- no loops. So
    loop-carried hazard patterns are not covered. Backward-loop generation is
    a future enhancement.

Running the fuzzer:
  # First compile RTL (uses fuzz/imem_fuzz.sv instead of rtl/imem.sv)
  cd /mnt/c/oh/riscv-core && python3 fuzz/run_diff.py --seed 1 --iters 20

  # Then scale up (--no-compile skips the recompile)
  python3 fuzz/run_diff.py --seed 1 --iters 200 --no-compile

--------------------------------------------------------------------------------
Physical design (OpenLane 2 / sky130A)
--------------------------------------------------------------------------------

Full P&R run via OpenLane 2.3.10, SkyWater 130 nm HD standard-cell library.

  Run                              | Clock          | Die area              | Cells  | DRC      | LVS    | Antenna
  ---------------------------------|----------------|-----------------------|--------|----------|--------|-----------------
  RUN_50MHz_typical_pass_ss_fail   | 20.0 ns (50 MHz) | 280,389 um^2 (0.280 mm^2) | 17,833 | 0        | unique | 35 nets / 40 pins
  RUN_33MHz_typical_pass_ss_fail   | 30.0 ns (33.3 MHz) | 280,389 um^2 (0.280 mm^2) | 29,237 | 0        | unique | 29 nets / 32 pins

Key numbers (50 MHz run):
  - Die: 524.185 x 534.905 um -> 0.280 mm^2
  - Core utilization: ~65%
  - Sequential cells: 2,885 flip-flops
  - Routed wirelength: 515,718 um (~51.6 cm)
  - Vias: 104,984 (all single-cut)
  - Power (vectorless, tt 25C 1.80V, 50 MHz): 11.75 mW total
  - DRC: 0 errors
  - LVS: circuits match uniquely (14,003 devices / 13,872 nets,
    layout vs schematic)
  - Antenna: 35 nets / 40 pins flagged (270 diodes inserted; antenna fix incomplete)

Timing (post-route, real wire parasitics):
  Setup slack at 20 ns (50 MHz) per corner:
    Corner             | Setup WNS | Hold WNS
    -------------------|-----------|---------
    nom_tt_025C_1v80   | +4.73 ns  | +0.33 ns
    nom_ff_n40C_1v95   | +9.06 ns  | +0.12 ns
    nom_ss_100C_1v60   | -5.76 ns  | +0.90 ns

  At 30 ns (33.3 MHz): tt +12.06 ns, ff +16.71 ns, ss -1.17 ns.

  Honest conclusion: 50 MHz closes at typical and fast corners. The slow
  corner (100 C, 1.60 V) misses setup at both 20 ns and 30 ns, and needs
  ~32 ns (~31 MHz) to close. Register-to-register worst slack at ss is
  -1.94 ns at 20 ns -- the combinational EX path (regfile read mux ->
  forward mux -> ALU -> EX/MEM) is the bottleneck.

  Note on the UART bug fix: the P&R runs were completed before the
  differential fuzzer found and fixed the is_uart_mem decode bug (see Fuzzer
  section). The fix is a one-line comparator narrowing -- the UART path is not
  on the critical path, and no meaningful area/timing change. P&R results are
  representative of the current design.

M-extension stubbed for P&R:
  rtl/muldiv.sv implements 64x64 multipliers and a 32-bit combinational
  divider in one cycle. Functionally correct (simulation) but ~40k gates +
  dominates synthesis time. syn/muldiv_stub.sv (returns 0) is used for P&R
  instead. A multi-cycle iterative divider is the correct architecture and
  is on the roadmap.

Layout screenshot:
  docs/figures/layout_klayout.png

How to reproduce P&R:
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

--------------------------------------------------------------------------------
Yosys synthesis (single-cycle baseline, generic cells)
--------------------------------------------------------------------------------

Pre-P&R check: 9,874 cells, 3,072 flip-flops, 0 CHECK problems.
  - alu: 1,461 / decoder: 283 / regfile: 3,069 / dmem: 4,218 / imem: 21 / cpu glue: 827

--------------------------------------------------------------------------------
How to run (simulation)
--------------------------------------------------------------------------------

Requires iverilog and vvp (Icarus Verilog 12+) and python3.

  cd sim

  # ALU
  iverilog -g2012 -o alu.out ../rtl/alu.sv ../tb/tb_alu.sv && vvp alu.out

  # Regfile
  iverilog -g2012 -o rf.out ../rtl/regfile.sv ../tb/tb_regfile.sv && vvp rf.out

  # Decoder
  iverilog -g2012 -o dec.out ../rtl/decoder.sv ../tb/tb_decoder.sv && vvp dec.out

  # Memory (uses sum1to10.s)
  cd .. && python3 tools/asm.py examples/sum1to10.s -o rtl/imem.sv && cd sim
  iverilog -g2012 -o mem.out ../rtl/imem.sv ../rtl/dmem.sv ../tb/tb_mem.sv && vvp mem.out

  # Single-cycle CPU (branch loop)
  iverilog -g2012 -o cpu.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/cpu.sv ../tb/tb_cpu.sv && vvp cpu.out

  # 5-stage pipeline (branch loop; needs csr_file + muldiv)
  iverilog -g2012 -o cpu_pipe.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_pipe.sv && vvp cpu_pipe.out

  # RV32M unit test
  iverilog -g2012 -o md.out ../rtl/muldiv.sv ../tb/tb_muldiv.sv && vvp md.out

  # Pipelined RV32M program
  cd .. && python3 tools/asm.py examples/rv32m_test.s -o rtl/imem.sv && cd sim
  iverilog -g2012 -o cpu_pipe_m.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_pipe_m.sv && vvp cpu_pipe_m.out

  # UART TX ("HI\n")
  cd .. && python3 tools/asm.py examples/uart_hi.s -o rtl/imem.sv && cd sim
  iverilog -g2012 -o cpu_uart.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_uart.sv && vvp cpu_uart.out

  # Fibonacci over UART
  cd .. && python3 tools/asm.py examples/fib_uart.s -o rtl/imem.sv && cd sim
  iverilog -g2012 -o cpu_fib.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_fib.sv && vvp cpu_fib.out

  # UART RX echo
  cd .. && python3 tools/asm.py examples/uart_echo.s -o rtl/imem.sv && cd sim
  iverilog -g2012 -o cpu_uart_rx.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_uart_rx.sv && vvp cpu_uart_rx.out

  # CSR / mcycle delta (expects 400 cycles)
  cd .. && python3 tools/asm.py examples/csr_test.s -o rtl/imem.sv && cd sim
  iverilog -g2012 -o cpu_csr.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_csr.sv && vvp cpu_csr.out

  # Trap test (ecall -> handler prints 'T', mret -> main prints "D\n")
  cd .. && python3 tools/asm.py examples/trap_test.s -o rtl/imem.sv && cd sim
  iverilog -g2012 -o cpu_trap.out ../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv ../tb/tb_cpu_trap.sv && vvp cpu_trap.out

--------------------------------------------------------------------------------
Waveforms
--------------------------------------------------------------------------------

Each CPU testbench writes a .vcd file. Open in GTKWave:
  gtkwave cpu_pipe.vcd

--------------------------------------------------------------------------------
Repository layout
--------------------------------------------------------------------------------

riscv-core/
├── rtl/          alu, regfile, decoder, muldiv, csr_file, dmem, imem, cpu, cpu_pipe
├── tb/           13 hand-written testbenches
├── tools/asm.py  two-pass RV32IM + Zicsr assembler
├── examples/     7 example .s programs (sum, rv32m, uart, fib, echo, csr, trap)
├── fuzz/         differential fuzzer
│   ├── golden.py, gen.py, run_diff.py, wb_dump.py
│   ├── imem_fuzz.sv, tb_fuzz.sv
│   └── tests/    FAIL_seed*.s (regression tests)
├── syn/          Yosys synthesis reports + muldiv_stub + SDC
├── pnr/          OpenLane 2 config + runs/ (50MHz, 33MHz)
├── docs/
│   ├── waveforms/branch_loop.png
│   └── figures/layout_klayout.png
├── sim/          build artifacts (ignored)
├── .gitignore
└── README.md

--------------------------------------------------------------------------------
Roadmap
--------------------------------------------------------------------------------

  [x] RV32IM + Zicsr + traps + UART TX/RX
  [x] 5-stage pipeline with forwarding + hazard handling
  [x] Two-pass assembler
  [x] Yosys synthesis + SKY130 mapping
  [x] OpenLane 2 P&R (50MHz typical pass, 33MHz typical pass; both ss-fail)
  [x] DRC 0, LVS unique, antenna 35/40 (incomplete but close)
  [x] Differential fuzzer (200/200, 39/39 coverage)
  [x] Real bug found and fixed (UART decode)
  [ ] Backward-loop generation in fuzzer
  [ ] Adversarial value injection (div/rem overflow cases)
  [ ] Zicsr + traps in fuzzer
  [ ] Formal verification (SymbiYosys)
  [ ] Multi-cycle iterative muldiv (removes combinational divider)
  [ ] SRAM macros for regfile/dmem (would close 50 MHz at ss)
  [ ] External interrupts (mip/mie, MTI/MEI)
