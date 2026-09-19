#!/usr/bin/env bash
# Build & run the Setu RVFI self-checking testbench under Icarus Verilog.
# Compiles setu_core with -DRISCV_FORMAL so its RVFI retirement port exists,
# runs the real setu_smoke program, and checks the riscv-formal invariants.
#
#   bash run_rvfi.sh          # positive run + negative control (both required)
#   bash run_rvfi.sh pos      # positive only: expect "RVFI: PASS"
#   bash run_rvfi.sh neg      # negative control only: expect "RVFI: FAIL"
#
# The testbench ends with $finish, so vvp exits 0 whatever the verdict. This
# script therefore exits non-zero unless the positive run prints "RVFI: PASS"
# and the negative control (a deliberately corrupted rvfi_order expectation)
# prints "RVFI: FAIL" — i.e. unless the checkers are proven load-bearing.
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
rm -f sim/tb_setu_rvfi
"$IVL" -g2012 -DRISCV_FORMAL -I "$G" -I rtl -o sim/tb_setu_rvfi \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" \
  "$G/gandiva_rvc.sv" \
  rtl/setu_core.sv rtl/setu_soc.sv tb/tb_setu_rvfi.sv 2>&1 | grep -viE "sorry|warning" || true
[ -x sim/tb_setu_rvfi ] || { echo "rvfi: iverilog did not produce sim/tb_setu_rvfi"; exit 1; }

# run_one <log> <extra vvp plusargs...> -> leaves the run's output in <log>
run_one() {
  local log="$1"; shift
  set +e
  "$VVP" sim/tb_setu_rvfi +IMEM="$(pwd)/programs/build/setu_smoke.hex" "$@" 2>&1 | tee "$log"
  local rc=${PIPESTATUS[0]}
  set -e
  [ "$rc" -eq 0 ] || { echo "rvfi: vvp exited $rc"; return 1; }
  return 0
}

MODE="${1:-both}"
status=0

if [ "$MODE" = "both" ] || [ "$MODE" = "pos" ]; then
  echo "Running Setu RVFI self-check (expect RVFI: PASS)..."
  run_one sim/tb_setu_rvfi.log || status=1
  if [ $status -eq 0 ]; then
    if grep -qE 'RVFI: FAIL|MISMATCH|FATAL' sim/tb_setu_rvfi.log; then
      echo "rvfi: the positive run reported a failing verdict"; status=1
    elif ! grep -q 'RVFI: PASS' sim/tb_setu_rvfi.log; then
      echo "rvfi: no PASS verdict in the positive run"; status=1
    fi
  fi
fi

if [ "$MODE" = "both" ] || [ "$MODE" = "neg" ]; then
  echo "Running NEGATIVE CONTROL (corrupted rvfi_order expectation)..."
  run_one sim/tb_setu_rvfi_neg.log +NEG=1 || status=1
  # The control is designed to FAIL: the script passes only when it does.
  if grep -q 'RVFI: PASS' sim/tb_setu_rvfi_neg.log; then
    echo "rvfi: negative control still reported PASS — checker (a) is not load-bearing"
    status=1
  elif ! grep -q 'RVFI: FAIL' sim/tb_setu_rvfi_neg.log; then
    echo "rvfi: negative control produced no verdict at all"; status=1
  else
    echo "rvfi: negative control correctly detected the corruption (NEG-OK)"
  fi
fi

exit $status
