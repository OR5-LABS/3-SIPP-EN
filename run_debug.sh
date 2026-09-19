#!/usr/bin/env bash
# Build & run the Setu RISC-V Debug-Module testbench under Icarus Verilog.
# Compiles setu_core with -DRISCV_DEBUG so its external Debug-Module port exists,
# runs the small setu_debug program, and drives the DM port to halt the core,
# abstract-READ a GPR, abstract-WRITE a GPR, resume, and confirm the resumed
# program uses the debug-written value.
#
#   bash run_debug.sh          # positive run + negative control (both required)
#   bash run_debug.sh pos      # positive only: expect "DEBUG: PASS"
#   bash run_debug.sh neg      # negative control only: expect "DEBUG: NEG-OK"
#
# The testbench ends with $finish, so vvp exits 0 whatever the verdict. This
# script therefore exits non-zero unless the positive run prints "DEBUG: PASS"
# and the negative control (abstract GPR write skipped) prints "DEBUG: NEG-OK",
# which is that control behaving as designed.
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
rm -f sim/tb_setu_debug
"$IVL" -g2012 -DRISCV_DEBUG -I "$G" -I rtl -o sim/tb_setu_debug \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" \
  "$G/gandiva_rvc.sv" \
  rtl/setu_core.sv tb/tb_setu_debug.sv 2>&1 | grep -viE "sorry|warning" || true
[ -x sim/tb_setu_debug ] || { echo "debug: iverilog did not produce sim/tb_setu_debug"; exit 1; }

# run_one <log> <extra vvp plusargs...> -> leaves the run's output in <log>
run_one() {
  local log="$1"; shift
  set +e
  "$VVP" sim/tb_setu_debug +IMEM="$(pwd)/programs/build/setu_debug.hex" "$@" 2>&1 | tee "$log"
  local rc=${PIPESTATUS[0]}
  set -e
  [ "$rc" -eq 0 ] || { echo "debug: vvp exited $rc"; return 1; }
  return 0
}

MODE="${1:-both}"
status=0

if [ "$MODE" = "both" ] || [ "$MODE" = "pos" ]; then
  echo "Running Setu Debug self-check (expect DEBUG: PASS)..."
  run_one sim/tb_setu_debug.log || status=1
  if [ $status -eq 0 ]; then
    if grep -qE 'DEBUG: FAIL|FATAL' sim/tb_setu_debug.log; then
      echo "debug: the positive run reported a failing verdict"; status=1
    elif ! grep -q 'DEBUG: PASS' sim/tb_setu_debug.log; then
      echo "debug: no PASS verdict in the positive run"; status=1
    fi
  fi
fi

if [ "$MODE" = "both" ] || [ "$MODE" = "neg" ]; then
  echo "Running NEGATIVE CONTROL (abstract GPR write skipped)..."
  run_one sim/tb_setu_debug_neg.log +NEG=1 || status=1
  # The control is designed so the debug-written value must be ABSENT: the
  # script passes only when the testbench confirms that (DEBUG: NEG-OK).
  if grep -q 'DEBUG: NEG-FAIL' sim/tb_setu_debug_neg.log; then
    echo "debug: negative control saw the debug value without the write"; status=1
  elif ! grep -q 'DEBUG: NEG-OK' sim/tb_setu_debug_neg.log; then
    echo "debug: negative control produced no verdict at all"; status=1
  else
    echo "debug: negative control behaved as designed (NEG-OK)"
  fi
fi

exit $status
