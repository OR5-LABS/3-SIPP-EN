<div align="center">

# 3-SIPP-EN

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IM-green" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Packet%20Engine-purple" alt="Extensions"/>
  <img src="https://img.shields.io/badge/Architecture-3--Stage%20Pipelined-blue" alt="Architecture"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A fast, lightweight **RV32IM** 3-stage in-order processor core in synthesizable SystemVerilog, engineered specifically for SmartNIC and data-plane packet-processing workloads. Instead of using high-latency peripheral coprocessors, 3-SIPP-EN integrates dedicated packet-header extraction, byte swapping, and Internet checksum folding directly into its execution datapath to sustain wire-speed performance.

<!-- Architectural diagram on hold per project roadmap -->

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IM` base (with native decoding of RV32A and RV32C) |
| **Pipeline** | 3-stage in-order (`Fetch` → `Decode+Execute` → `Writeback`) |
| **Packet Engine** | In-pipeline `PEXT` (header extraction/byte swap), `CKSUM` (Internet checksum folding), and match tables |
| **Execution Model** | Streamlined data-plane core: **No CSR file**, **no exception path**, **no privilege modes** |
| **Privilege Modes** | Machine (M) |
| **Misaligned Access** | Hardware-resolved unaligned loads and stores via multi-beat bus sequencing |
| **Debug** | Direct Debug-Module interface supporting external halt, resume, and GPR read/write |
| **Arch Compliance** | Official RISC-V International `riscv-tests` (60/77 PASS) |
| **Simulation Engine** | Cycle-accurate Verilator 5.0+ |
| **Target FPGA** | AMD Xilinx Artix-7 100T (Digilent Arty A7) |

---

## Features

- **3-Stage In-Order Pipeline:** Streamlined `F → DX → W` pipeline (Fetch, Decode+Execute, Writeback) with registered W-stage commit, WB→DX register forwarding, and EX→DX operand bypassing.
- **In-Pipeline Packet Engine:** Hardware packet operations decoded in DX and executed directly in the datapath:
  - **`PEXT`** (`custom-0`, `funct3=0`): Big-endian header byte extraction with automatic host little-endian swap and zero-extension.
  - **`CKSUM`** (`custom-0`, `funct3=1`): Ones'-complement Internet checksum step with 16-bit end-around carry folding.
  - **Match/Route Tables** (`MSET`, `MATCH`, `LPMSET`, `LPM`): Hardware lookup assist for packet forwarding rules.
- **Extended Instruction Support:** RV32IM base claimed and verified, with full native execution of RV32A atomics (`AMO<op>.W`, `LR.W`, `SC.W`) and RV32C compressed instructions.
- **Hardware Misaligned Access:** Built-in 2-beat memory FSM for misaligned halfword and word loads/stores spanning word boundaries (`rv32ui/ma_data` verified).
- **Direct Debug-Module Port:** Minimal direct debug interface (`-DRISCV_DEBUG`) supporting external halt, resume, status monitoring, and abstract-command GPR read/write without requiring a JTAG TAP controller.
- **RISC-V Formal Interface (RVFI):** Integrated retirement trace port (`-DRISCV_FORMAL`) checking exact retirement order, register writeback integrity, PC continuity, and memory write consistency.
- **Clean Synthesizable RTL:** Pure SystemVerilog design with no proprietary IP blocks or vendor-locked primitives.

---

## Resource Utilization

Synthesized and implemented with **AMD Vivado** targeting the **Digilent Arty A7-100T** FPGA (`xc7a100tcsg324-1`).

| Component / Target | Slice LUTs | Logic LUTs | Memory LUTs | Registers (FF) | DSP48E1 | Block RAM | LUT Utilization |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **3-SIPP-EN Core (OOC)** | **2,996** | 2,948 | 48 | **854** | **12** | **0** | **4.7%** |
## Benchmark Metrics

Measured in cycle-accurate Verilator simulation and bare-metal execution on physical FPGA silicon targeting the **Digilent Arty A7-100T** (`xc7a100tcsg324-1`).

| Benchmark | Simulation (Verilator) | FPGA (Arty A7-100T @ 50 MHz) |
| :--- | :--- | :--- |
| **CoreMark 1.0** (10 iterations) | **2.68 CoreMark/MHz** (372,663 cycles/iter, CRC Validated) | **2.68 CoreMark/MHz** (134.0 CoreMark) |
| **Dhrystone 2.1** (1,000 runs) | **1.025 DMIPS/MHz** (555 cycles/run, 90,087 Dhrystones/sec @ 50 MHz) | **1.025 DMIPS/MHz** (51.27 DMIPS) |

```bash
# Run CoreMark simulation
cd coremark && ./run_coremark_10.sh

# Run Dhrystone simulation
cd dhrystone && ./run_dhrystone.sh

# Build & run benchmarks on physical Arty A7-100T FPGA
cd coremark && ./run_coremark_arty.sh
cd dhrystone && ./run_dhrystone_arty.sh
```

Detailed results, compiler flags, and methodology: **[benchmarks.md](benchmarks.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation for benchmarks & verification |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders, co-simulation, report generation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware, test suites, and benchmarks |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Arty A7 |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A single top-level **Makefile** covers standard workflows. For running individual workflows use `build.sh` or the test runners.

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
./run_isa.sh          # official RISC-V ISA suite runner
./run_tests.sh        # regression runner against tests/expected.txt
```

### What each test covers

| Test | Target | What it covers |
| :--- | :--- | :--- |
| `build.sh` | SmartNIC smoke | Integer execution, multiplier/divider, custom packet engine |
| `run_debug.sh` | Debug Module | Direct Debug Module: halt, abstract GPR read/write, resume, plus negative control |
| `run_rvfi.sh` | RVFI check | RISC-V Formal Interface trace invariants checked over smoke program |
| `run_isa.sh` | ISA Compliance | Official RISC-V `riscv-tests` suites for RV32IM, RV32A, and RV32C |
| `run_tests.sh` | CI Regression | Full regression battery checked against `tests/expected.txt` |

Full pass/fail results and per-test details are in **[tests.md](tests.md)**.

---

## RISC-V Architectural Compliance

Verified against official **RISC-V International** `riscv-tests` suites (`rv32ui`, `rv32um`, `rv32ua`, `rv32uc`):

### Official Berkeley ISA Tests (`riscv-tests`)

```bash
make isa             # or: ./run_isa.sh
```

| Suite | Tests | Result |
| :--- | :---: | :---: |
| **rv32ui** (Base Integer) | 42 | **41/42 PASS** (1 skipped) |
| **rv32um** (Multiply/Divide) | 8 | **8/8 PASS** |
| **rv32ua** (Atomics) | 10 | **10/10 PASS** |
| **rv32uc** (Compressed) | 1 | **1/1 PASS** |
| **rv32mi** (Machine Mode / CSR) | 16 | **0/16 SKIPPED** (streamlined data-plane core without CSRs) |
| **Total** | **77** | **60/77 PASS (0 FAIL, 17 SKIPPED)** |

Negative control: corrupted `rv32ui/add` test is reliably flagged with `[ISA] FAIL riscv-tests test 2`.

---

## Packet Acceleration & Checksum Architecture

All domain-specific packet instructions use the RISC-V custom-0 major opcode (`0x0B`):

| Mnemonic | Operands | Operation | Description |
| :--- | :--- | :--- | :--- |
| `PEXT` | `rd, rs1, rs2` | `rd = bswap_extract(rs1, rs2[1:0])` | Big-endian header byte extraction with little-endian swap |
| `CKSUM` | `rd, rs1, rs2` | `rd = ones_comp_fold16(rs1 + rs2)` | 16-bit Internet checksum step with end-around carry |
| `MSET` | `idx, rs1, rs2`| `rule[idx] = {mask: rs1, value: rs2}` | Set exact-match classification filter entry |
| `MATCH` | `rd, rs1` | `rd = match_vector(rs1)` | Parallel match evaluation across classification rules |
| `LPMSET`| `idx, rs1, len`| `lpm_table[idx] = {prefix: rs1, len}` | Set Longest Prefix Match (LPM) route table entry |
| `LPM` | `rd, rs1` | `rd = lpm_lookup(rs1)` | Hardware longest-prefix match routing lookup |

---

## Repository Layout

```
3-SIPP-EN/
├── Makefile                    top-level build entry point (sim, test, bench, isa)
├── README.md                   core overview, specifications, and documentation
├── build.sh                    Verilator smoke build & test driver
├── run_debug.sh                Debug-Module verification driver
├── run_rvfi.sh                 RVFI retirement verification driver
├── run_isa.sh                  official riscv-tests ISA suite runner
├── run_tests.sh                regression runner (checks against tests/expected.txt)
├── benchmarks.md               CoreMark & Dhrystone methodology and results
├── tests.md                    full pass/fail results and architectural breakdown
├── rtl/
│   ├── three_sipp_en_core.sv   3-stage pipeline, packet engine (PEXT, CKSUM, MATCH)
│   └── three_sipp_en_soc.sv    minimal SoC top (IMEM, DRAM, tohost)
├── shared/
│   └── three_sipp_esr/rtl/     hardened stateless leaf cells (ALU, MulDiv, RegFile, RVC, Branch)
├── tb/                         testbenches (tb_three_sipp_en, debug, isa, rvfi)
├── coremark/                   CoreMark bare-metal port + run scripts
├── dhrystone/                  Dhrystone 2.1 bare-metal port + run scripts
├── programs/                   test assembly sources & hex generators
├── tests/                      verdict checking helpers & expected.txt regression golden
└── docs/                       design notes & architectural specifications
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
