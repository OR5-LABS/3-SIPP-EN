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

A compact **RV32IM** core written in SystemVerilog, built as a 3-stage in-order pipeline and engineered for SmartNIC and data-plane packet-processing workloads. It integrates dedicated packet-header extraction, byte swapping, and Internet checksum folding directly into its execution datapath.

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

## Resource Utilization

Implemented with **AMD Vivado 2023.2** on the **Arty A7-100T** (`xc7a100tcsg324-1`, slowest speed grade) at 105 MHz, timing met (WNS +0.178 ns, WHS +0.049 ns).

| Configuration | LUTs | Registers | BRAM | DSP |
| :--- | :---: | :---: | :---: | :---: |
| **Core** (`RV32IM` + packet engine) | 3,103 | 1,479 | 0 | 4 |
| Whole benchmark design (core, 96 KB RAM, UART) | 3,164 | 1,614 | 24 | 4 |

A compact configuration (`COMPACT=1`) takes **2,582 LUTs** at the same 105 MHz, with 3.735 CoreMark/MHz and 1.709 DMIPS/MHz on the board: [docs/compact.md](docs/compact.md).

---

## Benchmark Metrics

Measured on a Digilent Arty A7-100T at 105 MHz (RTL commit `9912394`), code and data in on-chip block RAM, GCC 14.2.0.

| Benchmark | Per MHz | At 105 MHz | Previous RTL, at 32 MHz |
| :--- | :---: | :---: | :---: |
| **CoreMark 1.0**, `rv32im` | **3.735 CoreMark/MHz** | 392.2 CoreMark | 3.606 (115.4) |
| **Dhrystone 2.1** (500,000 runs, no inlining) | **1.725 DMIPS/MHz** | 181.1 DMIPS | 1.678 (53.7) |

CoreMark ran 5,250 iterations (13.4 s) with the unmodified EEMBC sources. Board output and timing: [fpga/arty_bench/results/](fpga/arty_bench/results/). To reproduce, see [fpga/arty_bench/](fpga/arty_bench/). Compiler flags are in tests.md; scores built with other flags or memory systems are not directly comparable.

Detailed results: **[tests.md](tests.md)**

---

## Verification

RTL commit `9912394`. All tests are simulations, except the formal checks and the board.

| Test | Result |
| :--- | :--- |
| RISC-V certification tests | **89 of 89** |
| Bounded formal checks (`riscv-formal`), default configuration | 77 of 77; no counterexample within 10 cycles from reset (24 for `liveness`) |
| Random programs in lockstep with an instruction-set model | 2,400,000 instructions, 0 mismatches, debug halts included |
| Upstream `riscv-tests` | 62 of 62 |
| Repository scripts (smoke, debug, directed, trace) | 4 of 4 pass |
| Packet benchmark | correct result |
| Arty A7-100T | CoreMark and Dhrystone validated at 105 MHz |

Certification tests: `riscv-arch-test` `ff048d2` with expected results from the Sail model 0.17.1; only what the core declares is selected. The lockstep model is an independent instruction-set simulator written for this project. Failing `riscv-tests` need features the configuration does not have; each is listed in [tests.md](tests.md).

The compact configuration (`COMPACT=1`) passed the same simulation tests and also runs on the board at 105 MHz: [docs/compact.md](docs/compact.md). Not covered: exceptions, interrupts and privilege modes, which the core does not have, and the custom packet instructions in the certification suite. The formal checks cover the default configuration only, not the compact one, and do not check divider arithmetic. Details and logs: [tests.md](tests.md), [verif/results/](verif/results/).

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
