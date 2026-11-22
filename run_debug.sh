#!/usr/bin/env bash
# ============================================================================
# run_debug.sh — Build & run the Setu RISC-V Debug-Module testbench (Verilator).
#
#   bash run_debug.sh          # positive run + negative control (both required)
#   bash run_debug.sh pos      # positive only: expect "DEBUG: PASS"
#   bash run_debug.sh neg      # negative control only: expect "DEBUG: NEG-OK"
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

source tests/verdict.sh

VERILATOR="${VERILATOR:-verilator --binary --timing --timescale 1ns/1ps -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-PINMISSING -Wno-UNSIGNED}"
G=shared/gandiva/rtl
R=rtl

TCP=$(find_gcc) || { echo "ERROR: no RISC-V GCC found (set RISCV_TC)"; exit 1; }
GCC="${GCC:-$TCP-gcc}"
OBJCOPY="${OBJCOPY:-$TCP-objcopy}"

mkdir -p sim programs/build

CELLS=(
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv"
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv"
  "$G/gandiva_rvc.sv"
)

# Build the tiny debug program (RV32IM)
"$GCC" -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/setu_debug.S -o programs/build/setu_debug.elf
"$OBJCOPY" -O binary -j .text programs/build/setu_debug.elf programs/build/setu_debug.bin
python3 shared/sw/bin2hex.py programs/build/setu_debug.bin programs/build/setu_debug.hex > /dev/null

echo "Building Setu Debug TB (setu_core -DRISCV_DEBUG) with Verilator..."
$VERILATOR -DRISCV_DEBUG -I"$G" -I"$R" --top tb_setu_debug --Mdir sim/v_tb_setu_debug -o ../tb_setu_debug \
  "${CELLS[@]}" "$R/setu_core.sv" tb/tb_setu_debug.sv > sim/build_debug.log 2>&1 \
  || { tail -20 sim/build_debug.log; echo "debug: Verilator compilation failed"; exit 1; }

MODE="${1:-both}"
status=0

if [ "$MODE" = "both" ] || [ "$MODE" = "pos" ]; then
  echo "Running Setu Debug self-check (expect DEBUG: PASS)..."
  check_run tb_setu_debug '^DEBUG: PASS$' ./sim/tb_setu_debug +IMEM="$(pwd)/programs/build/setu_debug.hex"
fi

if [ "$MODE" = "both" ] || [ "$MODE" = "neg" ]; then
  echo "Running NEGATIVE CONTROL (abstract GPR write skipped)..."
  # In negative control, the write is skipped; the check confirms the debug value is absent
  # and prints "DEBUG: NEG-OK".
  check_run tb_setu_debug_neg '^DEBUG: NEG-OK' ./sim/tb_setu_debug +IMEM="$(pwd)/programs/build/setu_debug.hex" +NEG=1
  echo "debug: negative control behaved as designed (NEG-OK)"
fi

exit $status
