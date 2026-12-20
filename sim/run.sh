#!/usr/bin/env bash
# sim/run.sh — compile and run a testbench
# Usage: ./run.sh <asm-example> <testbench> [extra-tb-file]
set -e
EX="$1"; TB="$2"
cd "$(dirname "$0")/.."
python3 tools/asm.py "examples/$EX" -o rtl/imem.sv > /dev/null
cd sim
RTL="../rtl/alu.sv ../rtl/regfile.sv ../rtl/decoder.sv ../rtl/csr_file.sv ../rtl/imem.sv ../rtl/dmem.sv ../rtl/muldiv.sv ../rtl/cpu_pipe.sv"
iverilog -g2012 -o "out_${TB%.sv}.out" $RTL "../tb/$TB"
vvp "out_${TB%.sv}.out"
