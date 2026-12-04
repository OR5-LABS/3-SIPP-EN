#!/usr/bin/env bash
# ==============================================================================
# tests/run_coverage.sh — Aggregated RTL Line Coverage for 3-SIPP-EN (Verilator)
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

COVDIR="sim/cov"
mkdir -p "$COVDIR/dats"
rm -f "$COVDIR"/dats/*.dat

G="shared/three_sipp_esr/rtl"
R="rtl"
CELLS=(
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv"
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv"
  "$G/three_sipp_esr_rvc.sv"
)
VFLAGS="--binary --timing --coverage-line -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNOPTFLAT -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN -Wno-PINMISSING -Wno-UNSIGNED -I$G -I$R"

build_cov() {
  local name="$1"; shift
  verilator $VFLAGS --Mdir "$COVDIR/${name}_obj" -o "../tb_${name}" "$@" > /dev/null
}

echo "[COV-BUILD] Building coverage simulators..."
build_cov soc   "${CELLS[@]}" "$R/three_sipp_en_core.sv" "$R/three_sipp_en_soc.sv" tb/tb_three_sipp_en.sv --top-module tb_three_sipp_en
build_cov dbg   -DRISCV_DEBUG "${CELLS[@]}" "$R/three_sipp_en_core.sv" tb/tb_three_sipp_en_debug.sv --top-module tb_three_sipp_en_debug
build_cov isa   "${CELLS[@]}" "$R/three_sipp_en_core.sv" "$R/three_sipp_en_soc.sv" tb/tb_three_sipp_en_isa.sv --top-module tb_three_sipp_en_isa
build_cov rvfi  -DRISCV_FORMAL "${CELLS[@]}" "$R/three_sipp_en_core.sv" "$R/three_sipp_en_soc.sv" tb/tb_three_sipp_en_rvfi.sv --top-module tb_three_sipp_en_rvfi
build_cov arch  "${CELLS[@]}" "$R/three_sipp_en_core.sv" tb/tb_three_sipp_en_arch.sv --top-module tb_three_sipp_en_arch
build_cov alu   "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" tb/tb_three_sipp_esr_alu.sv --top-module tb_three_sipp_esr_alu

# 1. Compile test programs
TCP=$(command -v riscv-none-elf-gcc || command -v riscv32-unknown-elf-gcc || command -v riscv64-unknown-elf-gcc)
TCP_DIR=$(dirname "$TCP")
PREFIX=$(basename "$TCP" | sed 's/-gcc$//')
GCC="$TCP_DIR/$PREFIX-gcc"
OBJCOPY="$TCP_DIR/$PREFIX-objcopy"

mkdir -p programs/build
"$GCC" -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/three_sipp_en_smoke.S -o programs/build/three_sipp_en_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/three_sipp_en_smoke.elf programs/build/three_sipp_en_smoke.bin
python3 shared/sw/bin2hex.py programs/build/three_sipp_en_smoke.bin programs/build/three_sipp_en_smoke.hex > /dev/null

"$GCC" -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/three_sipp_en_debug.S -o programs/build/three_sipp_en_debug.elf
"$OBJCOPY" -O binary -j .text programs/build/three_sipp_en_debug.elf programs/build/three_sipp_en_debug.bin
python3 shared/sw/bin2hex.py programs/build/three_sipp_en_debug.bin programs/build/three_sipp_en_debug.hex > /dev/null

"$GCC" -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/three_sipp_en_cov.S -o programs/build/three_sipp_en_cov.elf
"$OBJCOPY" -O binary -j .text programs/build/three_sipp_en_cov.elf programs/build/three_sipp_en_cov.bin
python3 shared/sw/bin2hex.py programs/build/three_sipp_en_cov.bin programs/build/three_sipp_en_cov.hex > /dev/null

# 2. Run SoC, Debug, RVFI, and Closure tests
echo "[COV-RUN] Executing SoC, Debug, RVFI, and Closure tests..."
./"$COVDIR"/tb_soc  +IMEM=programs/build/three_sipp_en_smoke.hex +MAXCYC=100000 +verilator+coverage+file+"$COVDIR"/dats/smoke.dat > /dev/null
./"$COVDIR"/tb_soc  +IMEM=programs/build/three_sipp_en_cov.hex   +MAXCYC=100000 +verilator+coverage+file+"$COVDIR"/dats/cov.dat > /dev/null
./"$COVDIR"/tb_dbg  +IMEM=programs/build/three_sipp_en_debug.hex +verilator+coverage+file+"$COVDIR"/dats/dbg_pos.dat > /dev/null
./"$COVDIR"/tb_dbg  +IMEM=programs/build/three_sipp_en_debug.hex +NEG=1 +verilator+coverage+file+"$COVDIR"/dats/dbg_neg.dat > /dev/null
./"$COVDIR"/tb_rvfi +IMEM=programs/build/three_sipp_en_smoke.hex +verilator+coverage+file+"$COVDIR"/dats/rvfi_pos.dat > /dev/null
./"$COVDIR"/tb_rvfi +IMEM=programs/build/three_sipp_en_smoke.hex +NEG=1 +verilator+coverage+file+"$COVDIR"/dats/rvfi_neg.dat > /dev/null
./"$COVDIR"/tb_alu  +verilator+coverage+file+"$COVDIR"/dats/alu.dat > /dev/null

# 3. Run ISA tests
echo "[COV-RUN] Executing ISA compliance tests..."
for h in build/isa/*.hex; do
  [ -f "$h" ] || continue
  stem=$(basename "$h" .hex)
  ./"$COVDIR"/tb_isa +IMEM="$h" +MAXCYC=100000 +verilator+coverage+file+"$COVDIR"/dats/isa_${stem}.dat > /dev/null || true
done

# 4. Run Arch tests (if available)
if ls arch-test/build/*/*/*.hex &>/dev/null; then
  echo "[COV-RUN] Executing RISC-V arch-test suite..."
  i=0
  for h in arch-test/build/*/*/*.hex; do
    [ -f "$h" ] || continue
    i=$((i+1))
    ./"$COVDIR"/tb_arch +IMEM="$h" +SIG=/dev/null +MAXCYC=100000 +verilator+coverage+file+"$COVDIR"/dats/arch_${i}.dat > /dev/null || true
  done
fi

rm -rf "$COVDIR/ann_all"
verilator_coverage --annotate-all --annotate "$COVDIR/ann_all" --annotate-min 1 "$COVDIR"/dats/*.dat > /dev/null

python3 - << 'PY'
import os, re
ann_dir = "sim/cov/ann_all"
tot_i = 0; tot_c = 0
for fn in sorted(os.listdir(ann_dir)):
    if not fn.endswith(".sv") or fn.startswith("tb_"): continue
    inst = 0; cov = 0
    for l in open(os.path.join(ann_dir, fn)):
        m = re.match(r'^([%~ ])(\d+)\s', l)
        if m:
            inst += 1
            if int(m.group(2)) > 0: cov += 1
    if inst > 0:
        tot_i += inst; tot_c += cov
        print(f"{fn:28s}: {cov:4d}/{inst:4d} ({100*cov/inst:6.2f}%)")
print("-" * 45)
print(f"{'TOTAL RTL':28s}: {tot_c:4d}/{tot_i:4d} ({100*tot_c/tot_i:6.2f}%)")
PY
