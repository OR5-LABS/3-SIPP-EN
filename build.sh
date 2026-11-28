#!/usr/bin/env bash
# ============================================================================
# build.sh — Build & run the 3-SIPP-EN SmartNIC / packet-engine smoke (Verilator).
#
#   ./build.sh [sim|arch|arch-sim|clean]
#     arch-sim  build the architectural-test simulator only
#     arch      build it and run the official RISC-V Architecture Test suite
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

source tests/verdict.sh

ACTION="${1:-sim}"

if [[ "$ACTION" == "clean" ]]; then
  rm -rf sim programs/build build arch-test/build *.vcd coremark/src/*.elf coremark/src/*.bin coremark/src/*.hex dhrystone/src/*.elf dhrystone/src/*.bin dhrystone/src/*.hex
  echo "Cleaned"; exit 0
fi

VERILATOR="${VERILATOR:-verilator --binary --timing --timescale 1ns/1ps -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-PINMISSING -Wno-UNSIGNED}"
G=shared/three_sipp_esr/rtl
R=rtl

if [[ "$ACTION" == "arch-sim" || "$ACTION" == "arch" ]]; then
  mkdir -p sim
  echo "Building 3-SIPP-EN architectural-test simulator (Verilator)..."
  $VERILATOR -I"$G" -I"$R" --top tb_three_sipp_en_arch --Mdir sim/v_tb_three_sipp_en_arch -o ../tb_three_sipp_en_arch \
    "${CELLS[@]}" "$R/three_sipp_en_core.sv" tb/tb_three_sipp_en_arch.sv > sim/build_three_sipp_en_arch.log 2>&1 \
    || { tail -20 sim/build_three_sipp_en_arch.log; echo "build: Verilator compilation failed"; exit 1; }
  if [[ "$ACTION" == "arch" ]]; then
    echo "Running RISC-V Architectural Compliance Test suite..."
    exec python3 arch-test/run_arch_test.py
  fi
  exit 0
fi

TCP=$(find_gcc) || { echo "ERROR: no RISC-V GCC found (set RISCV_TC)"; exit 1; }
GCC="${GCC:-$TCP-gcc}"
OBJCOPY="${OBJCOPY:-$TCP-objcopy}"

mkdir -p sim programs/build

# Leaf cells in elaboration order
CELLS=(
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv"
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" "$G/three_sipp_esr_branch.sv"
)

# Compile smoke program (RV32IM, .text.init at IMEM 0 via shared link.ld)
"$GCC" -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/three_sipp_en_smoke.S -o programs/build/three_sipp_en_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/three_sipp_en_smoke.elf programs/build/three_sipp_en_smoke.bin
python3 shared/sw/bin2hex.py programs/build/three_sipp_en_smoke.bin programs/build/three_sipp_en_smoke.hex > /dev/null

echo "Building 3-SIPP-EN SoC (DISTINCT three_sipp_en_core RV32IM + in-pipeline PEXT/CKSUM) with Verilator..."
$VERILATOR -I"$G" -I"$R" --top tb_three_sipp_en --Mdir sim/v_tb_three_sipp_en -o ../tb_three_sipp_en \
  "${CELLS[@]}" "$R/three_sipp_en_core.sv" "$R/three_sipp_en_soc.sv" tb/tb_three_sipp_en.sv > sim/build_three_sipp_en.log 2>&1 \
  || { tail -20 sim/build_three_sipp_en.log; echo "build: Verilator compilation failed"; exit 1; }

echo "Running 3-SIPP-EN SmartNIC smoke..."
check_run smoke '^\[TB\] PASS$' ./sim/tb_three_sipp_en +IMEM="$(pwd)/programs/build/three_sipp_en_smoke.hex"
