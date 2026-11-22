#!/usr/bin/env bash
# ============================================================================
# build.sh — Build & run the Setu SmartNIC / packet-engine smoke (Verilator).
#
#   ./build.sh [sim|clean]
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

source tests/verdict.sh

ACTION="${1:-sim}"

if [[ "$ACTION" == "clean" ]]; then
  rm -rf sim programs/build build *.vcd coremark/src/*.elf coremark/src/*.bin coremark/src/*.hex dhrystone/src/*.elf dhrystone/src/*.bin dhrystone/src/*.hex
  echo "Cleaned"; exit 0
fi

VERILATOR="${VERILATOR:-verilator --binary --timing --timescale 1ns/1ps -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-PINMISSING -Wno-UNSIGNED}"
G=shared/gandiva/rtl
R=rtl

TCP=$(find_gcc) || { echo "ERROR: no RISC-V GCC found (set RISCV_TC)"; exit 1; }
GCC="${GCC:-$TCP-gcc}"
OBJCOPY="${OBJCOPY:-$TCP-objcopy}"

mkdir -p sim programs/build

# Leaf cells in elaboration order
CELLS=(
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv"
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" "$G/gandiva_branch.sv"
)

# Compile smoke program (RV32IM, .text.init at IMEM 0 via shared link.ld)
"$GCC" -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/setu_smoke.S -o programs/build/setu_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/setu_smoke.elf programs/build/setu_smoke.bin
python3 shared/sw/bin2hex.py programs/build/setu_smoke.bin programs/build/setu_smoke.hex > /dev/null

echo "Building Setu SoC (DISTINCT setu_core RV32IM + in-pipeline PEXT/CKSUM) with Verilator..."
$VERILATOR -I"$G" -I"$R" --top tb_setu --Mdir sim/v_tb_setu -o ../tb_setu \
  "${CELLS[@]}" "$R/setu_core.sv" "$R/setu_soc.sv" tb/tb_setu.sv > sim/build_setu.log 2>&1 \
  || { tail -20 sim/build_setu.log; echo "build: Verilator compilation failed"; exit 1; }

echo "Running Setu SmartNIC smoke..."
check_run smoke '^\[TB\] PASS$' ./sim/tb_setu +IMEM="$(pwd)/programs/build/setu_smoke.hex"
