#!/usr/bin/env bash
# formal/run_formal.sh — Run SymbiYosys BMC / Verilator formal elaboration check
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v sby &>/dev/null; then
  echo "Running SymbiYosys bounded model check..."
  sby -f formal/three_sipp_en.sby
else
  echo "sby not on PATH; running Verilator --lint-only formal SVA elaboration check..."
  verilator --lint-only -Wall -DFORMAL -DRISCV_FORMAL \
    -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINMISSING -Wno-TIMESCALEMOD -Wno-UNDRIVEN \
    -Ishared/three_sipp_esr/rtl -Irtl \
    shared/three_sipp_esr/rtl/three_sipp_esr_pkg.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_alu.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_regfile.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_muldiv.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_immgen.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_rvc.sv \
    rtl/three_sipp_en_core.sv formal/three_sipp_en_formal.sv --top-module three_sipp_en_formal
  echo "FORMAL ELABORATION: PASS (install sby + z3 to execute full BMC depth=25)"
fi
