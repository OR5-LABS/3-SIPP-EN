<div align="center">

# 3-SIPP-EN

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-2ea44f" alt="ISA"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-3.74-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-1.72-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-105%20MHz-0969da" alt="Artix-7 clock"/>
  <img src="https://img.shields.io/badge/Certification-89%2F89-2ea44f" alt="Certification"/>
  <img src="https://img.shields.io/badge/License-MIT-lightgrey" alt="License"/>
</p>

<p align="center">
  <a href="#performance">Performance</a> ·
  <a href="#verification">Verification</a> ·
  <a href="#build--test">Build &amp; Test</a> ·
  <a href="tests.md">Test report</a> ·
  <a href="https://or5.org">or5.org</a> ·
  <a href="https://www.linkedin.com/company/open-risc-v/">LinkedIn</a>
</p>

</div>

**A data-plane core for packet processing.** 3-SIPP-EN executes header extraction, Internet checksums and match and longest-prefix lookups as single instructions inside a 3-stage in-order RV32IMAC pipeline.

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IM` base (with native decoding of RV32A and RV32C) |
| **Microarchitecture** | 3-stage in-order (`F` → `X` → `W`), 128-entry BTB + 256-entry gshare + 8-entry return stack |
| **Packet Engine** | In-pipeline `PEXT`, `CKSUM`, and match/LPM lookup tables (`MSET`/`MATCH`/`LPMSET`/`LPM`) |
| **Privilege Modes** | None: no CSRs, exceptions or interrupts. `ECALL` executes as a no-op; `EBREAK` halts the core in `RISCV_DEBUG` builds only |
| **Bus Interfaces** | Native instruction and data ports for synchronous-read memory (address one cycle before data); no wait states, no AXI/AHB bridge |
| **Debug** | Direct run-control port (`RISCV_DEBUG`): halt, resume, GPR read/write, EBREAK entry. No JTAG, single-step or memory access |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **3-Stage In-Order Pipeline:** `F → X → W` with X-result bypassing; packet units work in W on bypassed operands, so they never wait for a preceding load
- **In-Pipeline Packet Engine:** Hardware packet operations (`PEXT` header field extraction from a network-order or as-loaded word, `CKSUM` 16-bit Internet checksum folding, and `MSET`/`MATCH`/`LPMSET`/`LPM` hardware lookup tables) executed directly in the datapath
- **Extended Instruction Support:** RV32IM base with native execution of RV32A atomics and RV32C compressed instructions
- **Hardware-Resolved Misalignment:** Built-in 2-beat memory FSM for unaligned halfword and word loads/stores without trapping
- **RISC-V Debug & RVFI:** Integrated direct debug interface (halt, abstract GPR read/write, resume) and RISC-V Formal Interface (RVFI) retirement trace port
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, simulated with Verilator and run on the Digilent Arty A7-100T

---

## Performance

Measured on a Digilent Arty A7-100T, code and data in on-chip block RAM, GCC 14.2.0. CoreMark uses the unmodified EEMBC sources and runs for more than 10 seconds; Dhrystone is built without inlining.

| Benchmark | Default | at 105 MHz | Compact | at 105 MHz |
| :--- | :---: | :---: | :---: | :---: |
| CoreMark, `rv32im` | **3.735 CoreMark/MHz** | 392.2 CoreMark | **3.735 CoreMark/MHz** | 392.2 CoreMark |
| Dhrystone 2.1 | **1.725 DMIPS/MHz** | 181.1 DMIPS | **1.709 DMIPS/MHz** | 179.5 DMIPS |

Board logs: [fpga/arty_bench/results/](fpga/arty_bench/results/). Compiler flags: [tests.md](tests.md). To reproduce the scores: [fpga/arty_bench/](fpga/arty_bench/).

---

## FPGA Implementation

Core only, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1` (slowest speed grade).

| | Default | Compact |
| :--- | :---: | :---: |
| Clock (timing met) | 105 MHz | 105 MHz |
| LUTs | 3,103 | **2,582** |
| Registers | 1,479 | 1,255 |
| DSP blocks | 4 | 4 |
| Block RAM | 0 | 0 |

The compact configuration has its own guide: [docs/compact.md](docs/compact.md). 

---

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V certification tests (`riscv-arch-test`, Sail reference) | **89 / 89** |
| Random-instruction lockstep against a reference model | 2.4 million instructions, 0 mismatches |
| Bounded formal verification (`riscv-formal`, default configuration) | **77 / 77** checks |
| Upstream `riscv-tests` | 62 / 62 |
| Regression suite and packet benchmark | all pass |
| Hardware | CoreMark and Dhrystone validated on the Arty A7-100T, both configurations |

The full test report, with the versions, configurations and logs behind each result, is in [tests.md](tests.md).

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Python** | 3.10 or later | Hex image conversion |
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
make directed     # directed tests, including halt/resume stress
make rvfi         # RISC-V Formal Interface trace self-check
make test         # full regression battery checked against tests/expected.txt
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All shell actions

```bash
./build.sh            # smoke test: ALU, packet-engine instructions, memory
./run_debug.sh        # direct debug module self-check + negative control
./run_directed.sh     # directed tests, including halt/resume stress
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
│   ├── three_sipp_fetch.sv     fetch, branch prediction, compressed-instruction alignment
│   ├── three_sipp_div.sv       iterative divider
│   ├── three_sipp_alu.sv       RV32I ALU
│   ├── three_sipp_en_core.sv   pipeline, custom instructions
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
