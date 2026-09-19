#!/usr/bin/env bash
# Build & run the Setu RVFI self-checking testbench under Icarus Verilog.
# Compiles setu_core with -DRISCV_FORMAL so its RVFI retirement port exists,
# runs the real setu_smoke program, and checks the riscv-formal invariants.
#
#   bash run_rvfi.sh          # positive: expect "RVFI: PASS"
#   bash run_rvfi.sh neg      # negative control: expect "RVFI: FAIL"
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

# (re)build the smoke program (RV32IM, all 32-bit instructions)
"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/setu_smoke.S -o programs/build/setu_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/setu_smoke.elf programs/build/setu_smoke.bin
python shared/sw/bin2hex.py programs/build/setu_smoke.bin programs/build/setu_smoke.hex

echo "Building Setu RVFI TB (setu_core -DRISCV_FORMAL)..."
"$IVL" -g2012 -DRISCV_FORMAL -I "$G" -I rtl -o sim/tb_setu_rvfi \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" \
  "$G/gandiva_rvc.sv" \
  rtl/setu_core.sv rtl/setu_soc.sv tb/tb_setu_rvfi.sv 2>&1 | grep -viE "sorry|warning" || true

NEGARG=""
if [ "${1:-}" = "neg" ]; then NEGARG="+NEG=1"; echo "Running NEGATIVE CONTROL (expect RVFI: FAIL)..."
else echo "Running Setu RVFI self-check..."; fi
"$VVP" sim/tb_setu_rvfi +IMEM="$(pwd)/programs/build/setu_smoke.hex" $NEGARG
