<div align="center">

# 3-SIPP-EN

**Fast, Lightweight 3-Stage 32-bit RISC-V Processor Core for SmartNIC & Packet Processing**

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow" alt="License: MIT"/></a>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5?logo=linkedin&logoColor=white" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-purple?logo=google-chrome&logoColor=white" alt="Visit or5.org"/></a>
</p>

</div>

---

**3-SIPP-EN** (formerly *3-SIPP-EN*) (*"bridge"*) is a 3-stage in-order 32-bit RISC-V processor core written in SystemVerilog, designed specifically for SmartNIC and data-plane packet-processing workloads. Instead of using peripheral MMIO coprocessors, 3-SIPP-EN integrates dedicated packet-header extraction and checksum acceleration directly inside its execution pipeline.

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IM` base (with native decoding and execution of RV32A and RV32C) |
| **Pipeline** | 3-stage in-order (`Fetch / Decode+Execute / Writeback`) |
| **Packet Engine** | In-pipeline `PEXT` (header extraction/byte swap), `CKSUM` (Internet checksum folding), and match tables |
| **Hardware Model** | Streamlined data-plane core: **No CSR file**, **no exception path**, **no privilege modes** |
| **Misaligned Access** | Hardware misaligned load/store handled via multi-beat bus sequencing |
| **Debug** | Direct Debug-Module interface supporting external halt, resume, and GPR read/write |
| **Simulation Engine** | Verilator 5.0+ (native) |
| **Arch Compliance** | Official RISC-V International `riscv-tests` (rv32ui, rv32um, rv32ua, rv32uc) |
| **Target FPGA** | Artix-7 100T (Digilent Arty A7) |

---

## Features

- **3-Stage In-Order Pipeline**: Streamlined `F → DX → W` pipeline (Fetch, Decode+Execute, Writeback) with registered W-stage commit, WB→DX register forwarding, and EX→DX operand bypassing.
- **In-Pipeline Packet Engine**: Hardware packet ops decoded in DX and executed directly in the datapath:
  - **`PEXT`** (`custom-0`, `funct3=0`): Big-endian header byte extraction with automatic host little-endian swap and zero-extension.
  - **`CKSUM`** (`custom-0`, `funct3=1`): Ones'-complement Internet checksum step with 16-bit end-around carry folding.
  - **Match/Route Tables** (`MSET`, `MATCH`, `LPMSET`, `LPM`): Hardware lookup assist for packet forwarding rules.
- **Instruction Support**: RV32IM base claimed and verified, with full native execution of RV32A atomics (`AMO<op>.W`, `LR.W`, `SC.W`) and RV32C compressed instructions.
- **Hardware Misaligned Access**: Built-in 2-beat memory FSM for misaligned halfword and word loads/stores spanning word boundaries (`rv32ui/ma_data` verified).
- **Direct Debug-Module Port**: Minimal direct debug interface (`-DRISCV_DEBUG`) supporting external halt, resume, status monitoring, and abstract-command GPR read and write without needing a JTAG TAP controller.
- **RISC-V Formal Interface (RVFI)**: Integrated retirement trace port (`-DRISCV_FORMAL`) checking exact retirement order, register writeback integrity, PC continuity, and memory write consistency.
- **Verilator-Native Test Environment**: High-performance compilation and simulation with Verilator 5.0+, full automated self-checking verdict harnesses, and positive/negative controls.

---

## Resource Utilization

Synthesized targeting the **Xilinx Artix-7 100T** (`xc7a100tcsg324-1`) on the Digilent Arty A7 evaluation board.

| Configuration | Slice LUTs | Registers (FF) | DSP48E1 | BRAM (36Kb) |
| :--- | :---: | :---: | :---: | :---: |
| 3-SIPP-EN Core (RV32IM + Packet Engine) | ~3,800 | ~1,600 | 8 | 0 |
| Evaluation SoC Subsystem | ~4,700 | ~1,800 | 8 | 4 |

---

## Benchmark Metrics

Measured in Verilator simulation.

| Benchmark | Result |
| :--- | :--- |
| CoreMark (10 iterations) | **2.68 CoreMark/MHz** |
| Dhrystone 2.1 (1,000 runs) | **1.025 DMIPS/MHz** |

```bash
cd coremark  && ./run_coremark.sh
cd dhrystone && ./run_dhrystone.sh
```

Detailed results, compiler flags, and methodology: **[benchmarks.md](benchmarks.md)**

---

## Requirements

| Tool | Version |
| :--- | :--- |
| Verilator | 5.0 or later |
| Python | 3.10 or later |
| RISC-V GCC | `riscv-none-elf-*` or `riscv64-unknown-elf-*` (needed for benchmarks, ISA tests) |
| Vivado | 2023.2 (optional, FPGA implementation only) |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A single top-level **Makefile** covers the most common workflows. For running individual workflows use `build.sh` or the test runners.

### Makefile targets

```bash
make              # compile RTL + run self-checking smoke test in Verilator
make debug        # run direct Debug-Module check (positive + negative)
make rvfi         # run RISC-V Formal Interface check (positive + negative)
make isa          # run official RISC-V ISA test suites (rv32ui, rv32um, rv32ua, rv32uc)
make test         # run complete regression suite against tests/expected.txt
make bench        # run CoreMark and Dhrystone 2.1 benchmarks
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All `build.sh` actions

```bash
./build.sh            # smoke test: ALU, packet-engine instructions, memory
./run_debug.sh        # direct debug module self-check + negative control
./run_rvfi.sh         # RVFI trace self-check + negative control
```

---

## Verification Suite

| Target | What is Covered |
| :--- | :--- |
| `build.sh` | SmartNIC smoke test: integer execution, multiplier/divider, custom packet engine |
| `run_debug.sh` | Direct Debug Module: halt, abstract GPR read/write, resume, plus negative control |
| `run_rvfi.sh` | RISC-V Formal Interface trace invariants checked over smoke program |
| `run_isa.sh` | Official RISC-V `riscv-tests` suites for RV32IM, RV32A, and RV32C |
| `run_tests.sh` | CI regression driver checking against `tests/expected.txt` |
| `coremark` | EEMBC CoreMark 1.0 bare-metal benchmark (validated execution) |
| `dhrystone` | Dhrystone 2.1 synthetic benchmark suite |

Full pass/fail results and per-test details are in **[tests.md](tests.md)**.

---

## RISC-V Architectural Compliance

Verified against official **RISC-V International** `riscv-tests` suites (`rv32ui`, `rv32um`, `rv32ua`, `rv32uc`):

```bash
make isa             # or: ./run_isa.sh
```

| Suite | Tests | Result |
| :--- | :---: | :---: |
| **rv32ui** (Base Integer) | 42 | **41/42 PASS** (1 skipped) |
| **rv32um** (Multiply/Divide) | 8 | **8/8 PASS** |
| **rv32ua** (Atomics) | 10 | **10/10 PASS** |
| **rv32uc** (Compressed) | 1 | **1/1 PASS** |
| **rv32mi** (Machine Mode / CSR) | 16 | **0/16 SKIPPED** (16 skipped) |
| **Total** | **77** | **60/77 PASS (0 FAIL, 17 SKIPPED)** |

Negative control: corrupted `rv32ui/add` test is reliably flagged with `[ISA] FAIL riscv-tests test 2`.

---

## Repository Layout

```
3-SIPP-EN/
├── Makefile                    top-level build entry point (sim, test, bench, isa)
├── build.sh                    Verilator smoke build & test driver
├── run_debug.sh                Debug-Module verification driver
├── run_rvfi.sh                 RVFI retirement verification driver
├── run_isa.sh                  official riscv-tests ISA suite runner
├── run_tests.sh                regression runner (checks against tests/expected.txt)
├── benchmarks.md               CoreMark & Dhrystone methodology and results
├── tests.md                    full pass/fail results and architectural breakdown
├── rtl/
│   ├── three_sipp_en_core.sv            3-stage pipeline, packet engine (PEXT, CKSUM, MATCH)
│   └── three_sipp_en_soc.sv             minimal SoC top (IMEM, DRAM, tohost)
├── shared/
│   └── three_sipp_esr/rtl/            hardened stateless leaf cells (ALU, MulDiv, RegFile, RVC, Branch)
├── tb/                         testbenches (tb_three_sipp_en, tb_three_sipp_en_debug, tb_three_sipp_en_isa, tb_three_sipp_en_rvfi)
├── coremark/                   CoreMark bare-metal port + run scripts
├── dhrystone/                  Dhrystone 2.1 bare-metal port + run scripts
├── programs/                   test assembly sources & hex generators
├── tests/                      verdict checking helpers & expected.txt regression golden
└── docs/                       design notes & architectural specifications
```

---

## License

Released under the [MIT License](LICENSE).
