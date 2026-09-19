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
rm -f sim/tb_setu
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_setu \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" "$G/gandiva_branch.sv" \
  rtl/setu_core.sv rtl/setu_soc.sv tb/tb_setu.sv 2>&1 | grep -viE "sorry|warning" || true
[ -x sim/tb_setu ] || { echo "setu smoke: iverilog did not produce sim/tb_setu"; exit 1; }

echo "Running Setu SmartNIC smoke..."
LOG=sim/tb_setu.log
set +e
"$VVP" sim/tb_setu +IMEM="$(pwd)/programs/build/setu_smoke.hex" 2>&1 | tee "$LOG"
vrc=${PIPESTATUS[0]}
set -e

# The testbench ends with $finish, so vvp exits 0 even on a failing verdict:
# the verdict line in the log is what decides this script's exit code.
[ "$vrc" -eq 0 ] || { echo "setu smoke: vvp exited $vrc"; exit 1; }
if grep -qE '\[TB\] (FAIL|TIMEOUT)|FATAL|MISMATCH|ERROR' "$LOG"; then
  echo "setu smoke: the testbench reported a failing verdict (see $LOG)"; exit 1
fi
grep -q '\[TB\] PASS' "$LOG" || {
  echo "setu smoke: no PASS verdict in the testbench output (see $LOG)"; exit 1; }
