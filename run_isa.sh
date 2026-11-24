#!/usr/bin/env bash
# ============================================================================
# run_isa.sh — build & run the OFFICIAL riscv-tests ISA suites on 3-SIPP-EN (Verilator).
#
# Suites: rv32ui and rv32um (the RV32IM base this core claims), plus rv32ua and
# rv32uc, because three_sipp_en_core also decodes and executes the RV32 'A' (LR/SC/AMO)
# and 'C' (compressed) instructions. rv32mi is enumerated and reported as SKIP:
# 3-SIPP-EN has no CSR file and no exception path at all, so none of those tests can
# produce a meaningful result here (see SKIP below for the per-test reason).
#
# The images run on the unmodified three_sipp_en_soc / three_sipp_en_core through
# tb/tb_three_sipp_en_isa.sv, which sets the SoC's DRAM_BASE parameter to 0 so the 32 KiB
# instruction memory and the 32 KiB data memory overlay one unified read/write
# memory at 0x0 — the single flat memory the riscv-tests sources expect — and
# loads the test image into both. The environment is
# third_party/compliance/env (see third_party/compliance/README.md).
#
# PASS = the test stores 1 to tohost (0x2000_0000). Anything else — a FAIL code,
# a TIMEOUT, a build error or no verdict at all — counts as a failure and makes
# this script exit non-zero.
#
# Usage: ./run_isa.sh [suite ...]        (default: rv32ui rv32um rv32ua rv32uc)
# ============================================================================
set -uo pipefail
cd "$(dirname "$0")"

source tests/verdict.sh

VERILATOR="${VERILATOR:-verilator --binary --timing --timescale 1ns/1ps -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-PINMISSING -Wno-UNSIGNED}"
G=shared/three_sipp_esr/rtl
R=rtl

TCP=$(find_gcc) || { echo "ERROR: no RISC-V GCC found (set RISCV_TC)"; exit 1; }
GCC="${GCC:-$TCP-gcc}"
OBJCOPY="${OBJCOPY:-$TCP-objcopy}"

CMP=third_party/compliance; ENV=$CMP/env
SUITES="${*:-rv32ui rv32um rv32ua rv32uc}"
OUT=build/isa
mkdir -p "$OUT" sim

# Tests that cannot produce a meaningful result on this core, and why. Each is
# reported as SKIP; none is dropped silently.
CSR_REASON="three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0); CSR instructions, ECALL and EBREAK retire as no-ops, so this test cannot trap and a 'pass' would be meaningless"
declare -A SKIP=(
  [rv32ui/fence_i]="needs Zifencei and writable instruction memory; three_sipp_en_core does not implement FENCE.I and three_sipp_en_soc's data port cannot write the instruction memory, so self-modifying code cannot work (built with _zifencei it reports riscv-tests test 2 failing)"
  [rv32mi/breakpoint]="$CSR_REASON"
  [rv32mi/csr]="$CSR_REASON"
  [rv32mi/illegal]="$CSR_REASON"
  [rv32mi/instret_overflow]="$CSR_REASON"
  [rv32mi/lh-misaligned]="$CSR_REASON"
  [rv32mi/lw-misaligned]="$CSR_REASON"
  [rv32mi/ma_addr]="$CSR_REASON"
  [rv32mi/ma_fetch]="$CSR_REASON"
  [rv32mi/mcsr]="$CSR_REASON"
  [rv32mi/pmpaddr]="$CSR_REASON"
  [rv32mi/sbreak]="$CSR_REASON"
  [rv32mi/scall]="$CSR_REASON"
  [rv32mi/shamt]="$CSR_REASON"
  [rv32mi/sh-misaligned]="$CSR_REASON"
  [rv32mi/sw-misaligned]="$CSR_REASON"
  [rv32mi/zicntr]="$CSR_REASON"
)

CELLS=(
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv"
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" "$G/three_sipp_esr_branch.sv"
)

echo "== Building the ISA harness (three_sipp_en_soc + three_sipp_en_core + tb_three_sipp_en_isa) with Verilator =="
$VERILATOR -I"$G" -I"$R" --top tb_three_sipp_en_isa --Mdir sim/v_tb_three_sipp_en_isa -o ../tb_three_sipp_en_isa \
  "${CELLS[@]}" "$R/three_sipp_en_core.sv" "$R/three_sipp_en_soc.sv" tb/tb_three_sipp_en_isa.sv > sim/build_isa.log 2>&1 \
  || { tail -20 sim/build_isa.log; echo "isa: Verilator compilation failed"; exit 1; }

# build_one <src> <tag> <march> -> $OUT/<tag>.hex
build_one() {
  local src="$1" tag="$2" march="$3"
  "$GCC" -march="$march" -mabi=ilp32 -nostdlib -nostartfiles -static -fno-pic \
    -mcmodel=medany -Wl,--no-relax -I "$ENV" -I "$OUT" -I "$CMP/riscv-tests/isa/macros/scalar" \
    -T "$ENV/link.ld" "$src" -o "$OUT/$tag.elf" 2>"$OUT/$tag.cc.log" || return 1
  "$OBJCOPY" -O binary "$OUT/$tag.elf" "$OUT/$tag.bin" || return 1
  python3 shared/sw/bin2hex.py "$OUT/$tag.bin" "$OUT/$tag.hex" >/dev/null || return 1
  return 0
}

pass=0; fail=0; skip=0; failed=""
for d in $SUITES rv32mi; do
  case "$d" in
    rv32uc) MARCH=rv32imac_zicsr ;;
    rv32ua) MARCH=rv32ima_zicsr  ;;
    *)      MARCH=rv32im_zicsr   ;;
  esac
  for src in "$CMP/riscv-tests/isa/$d"/*.S; do
    [ -f "$src" ] || continue
    t=$(basename "$src" .S)
    if [ -n "${SKIP[$d/$t]+x}" ]; then
      printf "  %-20s SKIP (%s)\n" "$d/$t" "${SKIP[$d/$t]}"; skip=$((skip+1)); continue
    fi
    if ! build_one "$src" "$d-$t" "$MARCH"; then
      printf "  %-20s FAIL [build error, see %s]\n" "$d/$t" "$OUT/$d-$t.cc.log"
      fail=$((fail+1)); failed="$failed $d/$t"; continue
    fi
    ./sim/tb_three_sipp_en_isa +IMEM="$(pwd)/$OUT/$d-$t.hex" > "$OUT/$d-$t.sim.log" 2>&1
    verdict=$(grep -m1 '\[ISA\]' "$OUT/$d-$t.sim.log")
    if grep -q '\[ISA\] PASS' "$OUT/$d-$t.sim.log"; then
      printf "  %-20s PASS\n" "$d/$t"; pass=$((pass+1))
    else
      printf "  %-20s FAIL [%s]\n" "$d/$t" "${verdict:-no verdict}"
      fail=$((fail+1)); failed="$failed $d/$t"
    fi
  done
done
echo "==== ISA: $pass passed, $fail failed, $skip skipped of $((pass+fail+skip)) ===="

# ---------------------------------------------------------------------------
# Negative control. rv32ui/add test 2 expects 0+0 == 0; corrupt that expectation
# to 1 in a scratch copy and the core must report riscv-tests test 2 failing
# (tohost = (2<<1)|1 = 5). A harness that never really executed the test bodies
# — one that fell straight through to RVTEST_PASS — would be caught here.
# ---------------------------------------------------------------------------
neg_ok=0
sed 's/TEST_RR_OP( 2,  add, 0x00000000, 0x00000000, 0x00000000 )/TEST_RR_OP( 2,  add, 0x00000001, 0x00000000, 0x00000000 )/' \
  "$CMP/riscv-tests/isa/rv64ui/add.S" > "$OUT/neg_add_body.S"
if cmp -s "$OUT/neg_add_body.S" "$CMP/riscv-tests/isa/rv64ui/add.S"; then
  echo "negative control UNEXPECTED: the corruption did not apply to rv64ui/add.S"
else
  printf '#include "riscv_test.h"\n#undef RVTEST_RV64U\n#define RVTEST_RV64U RVTEST_RV32U\n#include "neg_add_body.S"\n' \
    > "$OUT/neg_add.S"
  if build_one "$OUT/neg_add.S" neg_add rv32im_zicsr; then
    ./sim/tb_three_sipp_en_isa +IMEM="$(pwd)/$OUT/neg_add.hex" > "$OUT/neg_add.sim.log" 2>&1
    grep -q '\[ISA\] FAIL riscv-tests test 2' "$OUT/neg_add.sim.log" && neg_ok=1
  fi
fi
if [ $neg_ok = 1 ]; then
  echo "negative control (corrupted rv32ui/add test 2): correctly reported test 2 failing"
else
  echo "negative control UNEXPECTED: the corrupted rv32ui/add was not reported as test 2 failing"
  failed="$failed negative-control"
fi

if [ -n "$failed" ]; then echo "FAILED:$failed"; exit 1; fi
[ "$pass" -gt 0 ] || { echo "isa: no tests ran"; exit 1; }
exit 0
