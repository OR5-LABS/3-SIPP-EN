#!/usr/bin/env bash
# Build & run the Setu SmartNIC / packet-engine smoke under Icarus Verilog.
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

# compile the smoke (.text.init at IMEM 0 via the shared link.ld)
"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/setu_smoke.S -o programs/build/setu_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/setu_smoke.elf programs/build/setu_smoke.bin
python shared/sw/bin2hex.py programs/build/setu_smoke.bin programs/build/setu_smoke.hex

echo "Building Setu SoC (DISTINCT setu_core RV32IM + in-pipeline PEXT/CKSUM)..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_setu \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" "$G/gandiva_branch.sv" \
  rtl/setu_core.sv rtl/setu_soc.sv tb/tb_setu.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Setu SmartNIC smoke..."
"$VVP" sim/tb_setu +IMEM="$(pwd)/programs/build/setu_smoke.hex"
