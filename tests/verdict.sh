#!/usr/bin/env bash
# tests/verdict.sh — shared build & verdict check helpers for 3-SIPP-EN.
# Sourced by build.sh, run_debug.sh, run_rvfi.sh, run_isa.sh.

# Standard toolchain paths
if [[ -d "/opt/riscv/bin" && ":$PATH:" != *":/opt/riscv/bin:"* ]]; then
  export PATH="/opt/riscv/bin:$PATH"
fi

export VERILATOR="${VERILATOR:-verilator --binary --timing --timescale 1ns/1ps -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-PINMISSING -Wno-UNSIGNED}"

# Locate RISC-V GCC
find_gcc() {
  local pfx
  for pfx in "${RISCV_TC:+$RISCV_TC/}riscv-none-elf" "${RISCV_TC:+$RISCV_TC/}riscv32-unknown-elf" "${RISCV_TC:+$RISCV_TC/}riscv64-unknown-elf" riscv-none-elf riscv32-unknown-elf riscv64-unknown-elf; do
    if command -v "$pfx-gcc" > /dev/null 2>&1; then echo "$pfx"; return 0; fi
  done
  echo "ERROR: no RISC-V GCC found (set RISCV_TC)" >&2; return 1
}

# check_run <name> <PASS regex> <command...>
# Runs the command (output shown and saved in sim/<name>.log) and fails unless
# it exits 0, prints a line matching the PASS regex, and prints no
# FAIL / TIMEOUT / MISMATCH / %Error line.
check_run() {
  local name="$1" pat="$2" rc=0; shift 2
  mkdir -p sim
  "$@" 2>&1 | tee "sim/$name.log" || rc=$?
  if [[ $rc -ne 0 ]]; then echo "$name: FAILED (exit $rc)"; exit 1; fi
  if grep -aqE '\bFAIL|TIMEOUT|MISMATCH|%Error' "sim/$name.log" | grep -avE 'FAIL=0x'; then
    echo "$name: FAILED (failure reported)"; exit 1
  fi
  if ! grep -aqE "$pat" "sim/$name.log"; then
    echo "$name: FAILED (no PASS verdict)"; exit 1
  fi
}
