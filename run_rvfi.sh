#!/usr/bin/env bash
# ============================================================================
# run_rvfi.sh — Build & run the 3-SIPP-EN RVFI self-checking testbench (Verilator).
#
#   bash run_rvfi.sh          # positive run + negative control (both required)
#   bash run_rvfi.sh pos      # positive only: expect "RVFI: PASS"
#   bash run_rvfi.sh neg      # negative control only: expect "RVFI: FAIL"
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

# Build the smoke program (RV32IM, all 32-bit instructions)
"$GCC" -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/three_sipp_en_smoke.S -o programs/build/three_sipp_en_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/three_sipp_en_smoke.elf programs/build/three_sipp_en_smoke.bin
python3 shared/sw/bin2hex.py programs/build/three_sipp_en_smoke.bin programs/build/three_sipp_en_smoke.hex > /dev/null

echo "Building 3-SIPP-EN RVFI TB (three_sipp_en_core -DRISCV_FORMAL) with Verilator..."
$VERILATOR -DRISCV_FORMAL -I"$G" -I"$R" --top tb_three_sipp_en_rvfi --Mdir sim/v_tb_three_sipp_en_rvfi -o ../tb_three_sipp_en_rvfi \
  "${CELLS[@]}" "$R/three_sipp_fetch.sv" "$R/three_sipp_div.sv" "$R/three_sipp_alu.sv" "$R/three_sipp_en_core.sv" "$R/three_sipp_en_soc.sv" tb/tb_three_sipp_en_rvfi.sv > sim/build_rvfi.log 2>&1 \
  || { tail -20 sim/build_rvfi.log; echo "rvfi: Verilator compilation failed"; exit 1; }

MODE="${1:-both}"
status=0

if [ "$MODE" = "both" ] || [ "$MODE" = "pos" ]; then
  echo "Running 3-SIPP-EN RVFI self-check (expect RVFI: PASS)..."
  check_run tb_three_sipp_en_rvfi '^RVFI: PASS$' ./sim/tb_three_sipp_en_rvfi +IMEM="$(pwd)/programs/build/three_sipp_en_smoke.hex"
fi

if [ "$MODE" = "both" ] || [ "$MODE" = "neg" ]; then
  echo "Running NEGATIVE CONTROL (corrupted rvfi_order expectation)..."
  log="sim/tb_three_sipp_en_rvfi_neg.log"
  ./sim/tb_three_sipp_en_rvfi +IMEM="$(pwd)/programs/build/three_sipp_en_smoke.hex" +NEG=1 2>&1 | tee "$log" || true
  # The control is designed to FAIL: the script passes only when it does.
  if grep -q 'RVFI: PASS' "$log"; then
    echo "rvfi: negative control still reported PASS — checker (a) is not load-bearing"
    status=1
  elif ! grep -q 'RVFI: FAIL' "$log"; then
    echo "rvfi: negative control produced no verdict at all"
    status=1
  else
    echo "rvfi: negative control correctly detected the corruption (NEG-OK)"
  fi
fi

exit $status
