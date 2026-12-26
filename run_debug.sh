#!/usr/bin/env bash
# ============================================================================
# run_debug.sh — Build & run the 3-SIPP-EN RISC-V Debug-Module testbench (Verilator).
#
#   bash run_debug.sh          # positive run + negative control (both required)
#   bash run_debug.sh pos      # positive only: expect "DEBUG: PASS"
#   bash run_debug.sh neg      # negative control only: expect "DEBUG: NEG-OK"
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

source tests/verdict.sh

VERILATOR="${VERILATOR:-verilator --binary --timing --timescale 1ns/1ps -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-PINMISSING -Wno-UNSIGNED}"
G=shared/three_sipp_esr/rtl
R=rtl

TCP=$(find_gcc) || { echo "ERROR: no RISC-V GCC found (set RISCV_TC)"; exit 1; }
GCC="${GCC:-$TCP-gcc}"
OBJCOPY="${OBJCOPY:-$TCP-objcopy}"

mkdir -p sim programs/build

CELLS=(
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_regfile.sv"
  "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv"
  "$G/three_sipp_esr_rvc.sv"
)

# Build the tiny debug program (RV32IM)
"$GCC" -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/three_sipp_en_debug.S -o programs/build/three_sipp_en_debug.elf
"$OBJCOPY" -O binary -j .text programs/build/three_sipp_en_debug.elf programs/build/three_sipp_en_debug.bin
python3 shared/sw/bin2hex.py programs/build/three_sipp_en_debug.bin programs/build/three_sipp_en_debug.hex > /dev/null

echo "Building 3-SIPP-EN Debug TB (three_sipp_en_core -DRISCV_DEBUG) with Verilator..."
$VERILATOR -DRISCV_DEBUG -I"$G" -I"$R" --top tb_three_sipp_en_debug --Mdir sim/v_tb_three_sipp_en_debug -o ../tb_three_sipp_en_debug \
  "${CELLS[@]}" "$R/three_sipp_fetch.sv" "$R/three_sipp_div.sv" "$R/three_sipp_alu.sv" "$R/three_sipp_en_core.sv" tb/tb_three_sipp_en_debug.sv > sim/build_debug.log 2>&1 \
  || { tail -20 sim/build_debug.log; echo "debug: Verilator compilation failed"; exit 1; }

MODE="${1:-both}"
status=0

if [ "$MODE" = "both" ] || [ "$MODE" = "pos" ]; then
  echo "Running 3-SIPP-EN Debug self-check (expect DEBUG: PASS)..."
  check_run tb_three_sipp_en_debug '^DEBUG: PASS$' ./sim/tb_three_sipp_en_debug +IMEM="$(pwd)/programs/build/three_sipp_en_debug.hex"
fi

if [ "$MODE" = "both" ] || [ "$MODE" = "neg" ]; then
  echo "Running NEGATIVE CONTROL (abstract GPR write skipped)..."
  # In negative control, the write is skipped; the check confirms the debug value is absent
  # and prints "DEBUG: NEG-OK".
  check_run tb_three_sipp_en_debug_neg '^DEBUG: NEG-OK' ./sim/tb_three_sipp_en_debug +IMEM="$(pwd)/programs/build/three_sipp_en_debug.hex" +NEG=1
  echo "debug: negative control behaved as designed (NEG-OK)"
fi

exit $status
