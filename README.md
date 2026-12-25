<div align="center">

# 3-SIPP-EN

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IM-green" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Packet%20Engine-blue" alt="Extensions"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A compact **RV32IM** core written in SystemVerilog, built as a 3-stage in-order pipeline and engineered for SmartNIC and data-plane packet-processing workloads. It integrates dedicated packet-header extraction, byte swapping, and Internet checksum folding directly into its execution datapath to sustain wire-speed performance.

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IM` base (with native decoding of RV32A and RV32C) |
| **Microarchitecture** | 3-stage in-order pipeline (`Fetch` → `Decode+Execute` → `Writeback`) |
| **Packet Engine** | In-pipeline `PEXT`, `CKSUM`, and match/LPM lookup tables (`MSET`/`MATCH`/`LPMSET`/`LPM`) |
| **Privilege Modes** | Machine (M) — streamlined data-plane core (no CSR file or exception path) |
| **Bus Interfaces** | Native Harvard IMEM/DRAM memory ports |
| **Debug** | Direct Debug-Module interface (`RISCV_DEBUG`) |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **3-Stage In-Order Pipeline:** Streamlined `F → DX → W` pipeline with registered W-stage commit, WB→DX register forwarding, and EX→DX operand bypassing
- **In-Pipeline Packet Engine:** Hardware packet operations (`PEXT` big-endian header extraction/swap, `CKSUM` 16-bit Internet checksum folding, and `MSET`/`MATCH`/`LPMSET`/`LPM` hardware lookup tables) executed directly in the datapath
- **Extended Instruction Support:** RV32IM base with native execution of RV32A atomics and RV32C compressed instructions
- **Hardware-Resolved Misalignment:** Built-in 2-beat memory FSM for unaligned halfword and word loads/stores without trapping
- **RISC-V Debug & RVFI:** Integrated direct debug interface (halt, abstract GPR read/write, resume) and RISC-V Formal Interface (RVFI) retirement trace port
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, tested on Digilent Arty A7-100T and verified across Verilator and Vivado

---

## Resource Utilization

Synthesized and implemented using **AMD Vivado 2023.2** targeting the **Arty A7-100T** (`xc7a100tcsg324-1`) evaluation board.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **Default** (`RV32IM` + Packet Engine) | 2,996 | 0 | 12 |

---

## Benchmark Metrics

Measured on a Digilent Arty A7-100T at 32 MHz.

| Benchmark | Per MHz | At 32 MHz |
| :--- | :--- | :--- |
| **CoreMark 1.0** (1408 iterations) | **3.606 CoreMark/MHz** | 115.4 CoreMark |
| **Dhrystone 2.1** (500,000 runs, no inlining) | **1.678 DMIPS/MHz** | 53.7 DMIPS |

Toolchain: GCC 14.2.0.

- CoreMark: `-march=rv32im_zicsr -mabi=ilp32 -O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`
- Dhrystone: `-march=rv32im_zicsr -mabi=ilp32 -O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`

Code and data run from on-chip block RAM. To reproduce, see [fpga/arty_bench/](fpga/arty_bench/).

Detailed results: **[tests.md](tests.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Python** | 3.10 or later | Test-program builders and co-simulation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware and test programs |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Digilent Arty A7-100T (xc7a100tcsg324-1) |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A single top-level **Makefile** covers the most common workflows. For fine-grained control every action is also available directly through the shell runners.

### Makefile targets

```bash
make              # compile RTL + run self-checking smoke test
make debug        # direct Debug-Module check (positive + negative)
make rvfi         # RISC-V Formal Interface trace self-check
make test         # full regression battery checked against tests/expected.txt
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All shell actions

```bash
./build.sh            # smoke test: ALU, packet-engine instructions, memory
./run_debug.sh        # direct debug module self-check + negative control
./run_rvfi.sh         # RVFI trace self-check + negative control
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

Every action exits non-zero if the testbench reports `FAIL`, `TIMEOUT`, `MISMATCH`, or does not print its `PASS` verdict.

For in depth results and per-test details: **[tests.md](tests.md)**.

---

## Repository Layout

```
3-SIPP-EN/
├── Makefile                    top-level build & test entry point
├── build.sh                    Verilator smoke build & test driver
├── run_debug.sh                Debug-Module verification driver
├── run_rvfi.sh                 RVFI retirement verification driver
├── run_tests.sh                regression runner (checks against tests/expected.txt)
├── tests.md                    comprehensive verification & test report
├── rtl/
│   ├── three_sipp_en_core.sv   3-stage pipeline, packet engine (PEXT, CKSUM, MATCH)
│   └── three_sipp_en_soc.sv    minimal SoC wrapper (IMEM, DRAM, tohost)
├── shared/
│   └── three_sipp_esr/rtl/     shared leaf cells (ALU, MulDiv, RegFile, RVC, Branch)
├── tb/                         testbenches (tb_three_sipp_en, debug, rvfi)
├── programs/                   assembly smoke test builders
├── tests/                      verdict checking helpers & expected.txt baseline
└── docs/                       design notes & architectural specifications
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
