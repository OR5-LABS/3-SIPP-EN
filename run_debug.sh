#!/usr/bin/env bash
# Build & run the Setu RISC-V Debug-Module testbench under Icarus Verilog.
# Compiles setu_core with -DRISCV_DEBUG so its external Debug-Module port exists,
# runs the small setu_debug program, and drives the DM port to halt the core,
# abstract-READ a GPR, abstract-WRITE a GPR, resume, and confirm the resumed
# program uses the debug-written value.
#
#   bash run_debug.sh          # positive: expect "DEBUG: PASS"
#   bash run_debug.sh neg      # negative control: expect "DEBUG: NEG-OK"
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

# build the tiny debug program (RV32IM)
"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/setu_debug.S -o programs/build/setu_debug.elf
"$OBJCOPY" -O binary -j .text programs/build/setu_debug.elf programs/build/setu_debug.bin
python shared/sw/bin2hex.py programs/build/setu_debug.bin programs/build/setu_debug.hex

echo "Building Setu Debug TB (setu_core -DRISCV_DEBUG)..."
"$IVL" -g2012 -DRISCV_DEBUG -I "$G" -I rtl -o sim/tb_setu_debug \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" \
  "$G/gandiva_rvc.sv" \
  rtl/setu_core.sv tb/tb_setu_debug.sv 2>&1 | grep -viE "sorry|warning" || true

NEGARG=""
if [ "${1:-}" = "neg" ]; then NEGARG="+NEG=1"; echo "Running NEGATIVE CONTROL (expect DEBUG: NEG-OK)..."
else echo "Running Setu Debug self-check (expect DEBUG: PASS)..."; fi
"$VVP" sim/tb_setu_debug +IMEM="$(pwd)/programs/build/setu_debug.hex" $NEGARG
