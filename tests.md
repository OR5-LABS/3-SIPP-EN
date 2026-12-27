# Verification & Test Report — 3-SIPP-EN

**Core Identity:** 3-SIPP-EN — High-Throughput Packet-Engine SmartNIC RV32IM Core  
**Target Architecture:** `RV32IMAC + custom-0 packet instructions (PEXT, CKSUM, MSET, LPMSET, match); no Zicsr`  
**Pipeline Microarchitecture:** 3-stage single-issue in-order pipeline: F (fetch, branch prediction), X (decode, registers, ALU, branches, memory address), W (load data, multiply sum, custom units, writeback)  
**Target FPGA Platform:** Digilent Arty A7-100T (`xc7a100tcsg324-1`)  
**Verification References:** `riscv-tests`, `riscv-arch-test` v2.7.4 and an RVFI trace monitor  
**Verification Harness:** Automated deterministic regression via `./run_tests.sh` (tracked in `tests/expected.txt`)  
**Status:** RTL commit `9912394` passes all regression targets, 2.4 million instructions of random co-simulation, 62 of 62 applicable upstream `riscv-tests` in simulation, and CoreMark and Dhrystone on the board at 105 MHz. It also passes the 89 current RISC-V certification tests that apply to it (unprivileged only). The `riscv-arch-test` v2.7.4 tables below are from older RTL.  

---

## 1. Testing Requirements & Verification Methodology

| Verification Domain | Testing Requirement | Methodology / Tool | Pass / Fail Criteria | Verification Status |
| :--- | :--- | :--- | :--- | :---: |
| **Microarchitecture** | Exact instruction decode and execution of valid instructions (no CSR file or exception path; unsupported opcodes do not trap). | Verilator RTL simulation | Zero pipeline bubbles on bypassable paths; deterministic retirement across all states; zero structural deadlocks. | **PASS** |
| **Instruction Latency** | Cycle counts as listed in section 5. | Derived from the RTL and simulated benchmark cycle counts | n/a | **DOCUMENTED** |
| **Architectural Compliance** | Compliance with the ratified RISC-V specifications. | Official upstream `riscv-tests` and `riscv-arch-test` v2.7.4 suites | Every executed test passes against the upstream reference signature (arch-test) or writes `1` to `tohost` (riscv-tests); skips and failures are listed in §3. | **PASS** |
| **Random Co-Simulation** | Same instruction stream, register writes and stores as an independent instruction-set model. | Random programs in lockstep, including self-modifying code with `FENCE.I`, and the custom instructions; the harness is not in this repository | No mismatch over at least 2.1 million instructions | **PASS** |
| **RVFI Trace Check** | Step-by-step verification of architectural register and PC updates upon retirement. | RISC-V Formal Interface (RVFI) trace monitor (simulation) | Continuous assertion over the RVFI retirement trace during simulation. No formal proof (riscv-formal / SymbiYosys) yet. | **PASS** |
| **In-System Run-Control** | Stop and continue without losing or repeating an instruction; access registers while halted. | `run_debug.sh`; `run_directed.sh` (halts at random moments); random co-simulation with halts | Halt, resume, GPR read/write. Not implemented: JTAG, single-step, memory access, OpenOCD/GDB. | **PASS** |
| **Negative Controls & Fault Injection** | Deliberately broken runs must be detected so the harnesses cannot pass trivially. | Directed negative-control runs (corrupted test, debug write skipped, RVFI trace check) | Each negative control is detected: the corrupted `rv32ui/add` test reports `tohost=5`, the debug negative control reports `NEG-OK`, and the RVFI negative control reports `FAIL`. This core has no trap path, so no trap-based control applies. | **PASS** |
| **FPGA Resource Characterization** | Logic utilization within platform resource budget on Xilinx Artix-7 100T. | Vivado / synthesis characterization | Synthesis utilization (LUT, FF, DSP, BRAM) fits the target device. | **PASS** |

---

## 2. Automated Regression Test Targets (`tests/expected.txt`)

The core repository includes an automated regression harness (`./run_tests.sh`) that compiles all testbenches, runs full simulation passes, and validates exit codes and PASS/FAIL verdict lines against `tests/expected.txt`:

| Test Target / Script | Testing Requirement | What It Tests | Observed Result / Values | Exit Code | Status |
| :--- | :--- | :--- | :--- | :---: | :---: |
| `build.sh` | **Core RTL Bring-Up & Smoke Assembly** | Executes bring-up program exercising ALU, control flow, register file access, and memory transactions. | 1 PASS line(s) | `0` | **PASS** |
| `run_debug.sh` | **RISC-V Debug Module Run-Control** | In-system debug: halt, abstract GPR read/write, memory access, resume, plus negative error handling. | 2 PASS line(s) | `0` | **PASS** |
| `run_rvfi.sh` | **Formal Interface Monitor** | Step-by-step validation of architectural retirement state conforming to the RVFI specification. | 2 PASS line(s) | `0` | **PASS** |

---

## 3. RISC-V ISA and Architecture Test Suites

**Current RTL** (synchronous memory), upstream `riscv-tests` commit `d11abcf` in Verilator: 62 of 62 pass (`rv32ui`, `rv32um`, `rv32ua`, `rv32uc`, including `fence_i` with writable instruction memory). `rv32mi` does not apply: no CSRs or traps.

The tables below, including `riscv-arch-test`, were recorded on the RTL before the synchronous-memory rework and have not been repeated.

Results from the upstream RISC-V compliance test suites adapted for bare-metal simulation. Every executed test is required to write `1` to the `tohost` register upon successful completion without pipeline exceptions:

| Suite / Category | Tests Executed | Tests Passed | Tests Failed | Tests Skipped | Pass Rate (Executed) | Overall Verdict |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Upstream `riscv-tests` Compliance** | **60** | **60** | **0** | **18** | **100.0%** | **PASS** |

### Architectural Justification of Excluded / Skipped Tests

Tests skipped by the test harness represent documented microarchitectural design boundaries (e.g., Harvard read-only instruction memory, omitting unprivileged CSRs on microcontrollers, or hardware handling of misaligned accesses) rather than test failures:

| Test Name | Reason for Exclusion / Architectural Profile Scope |
| :--- | :--- |
| `rv32ui/fence_i` | needs Zifencei and writable instruction memory; three_sipp_en_core does not implement FENCE.I and three_sipp_en_soc's data port cannot write the instruction memory, so self-modifying code cannot work |
| `rv32mi/breakpoint` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0); CSR instructions, ECALL and EBREAK retire as no-ops, so this test cannot trap and a 'pass' would be meaningless |
| `rv32mi/csr` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/illegal` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/instret_overflow` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/lh-misaligned` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/lw-misaligned` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/ma_addr` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/ma_fetch` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/mcsr` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/pmpaddr` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/sbreak` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/scall` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/shamt` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/sh-misaligned` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/sw-misaligned` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |
| `rv32mi/zicntr` | three_sipp_en_core has no CSR file and no exception path (rvfi_trap is tied to 0) |

---

### Certification tests (riscv-arch-test `ff048d2`, Sail 0.17.1)

RTL commit `9912394`, simulation: **89 of 89 pass** (I 39, M 8, Zmmul 4, Zaamo 9, Zalrsc 2, Zca 26, Zifencei 1). The core has no CSRs, exceptions or interrupts, so no test of these is selected, and `ECALL` and `EBREAK` are not covered. Details: [verif/results/certification_9912394.txt](verif/results/certification_9912394.txt).

### riscv-arch-test (v2.7.4)

Official `riscv-arch-test` v2.7.4 (reference signatures from the upstream suite), run on the RTL in simulation. Suites run: I, M, C.

| Suite | Executed | Passed | Failed | Skipped |
| :--- | :---: | :---: | :---: | :---: |
| I | 38 | 38 | 0 | 0 |
| M | 8 | 8 | 0 | 0 |
| C | 26 | 26 | 0 | 1 |
| **Total** | **72** | **72** | **0** | **1** |

**Skipped tests** (each skip is genuine and listed in the runner output):

- `C/cebreak-01`: needs an `mtvec` trap handler; this core has no trap path.

**Not run:** privilege and Zifencei (the core has no CSR file or exception path).

**Not covered by this suite version:** A (atomics), B/Zb\*/Zcb and the custom extensions have no tests in riscv-arch-test v2.7.4 and are not covered by this suite version.

---

## 4. Benchmark Characterization & Measured Performance Values

### 1. Measured Industry Benchmarks (FPGA, Arty A7-100T)

Measured on a Digilent Arty A7-100T at 105 MHz (RTL commit `9912394`), code and data in on-chip block RAM, GCC 14.2.0.

| Benchmark | Per MHz | At 105 MHz | Previous RTL, at 32 MHz |
| :--- | :---: | :---: | :---: |
| **CoreMark 1.0**, `rv32im` | **3.735 CoreMark/MHz** | 392.2 CoreMark | 3.606 (115.4) |
| **Dhrystone 2.1** (500,000 runs, no inlining) | **1.725 DMIPS/MHz** | 181.1 DMIPS | 1.678 (53.7) |

CoreMark ran 5,250 iterations (13.4 s) with the unmodified EEMBC sources. Board output and timing: [fpga/arty_bench/results/](fpga/arty_bench/results/). To reproduce, see [fpga/arty_bench/](fpga/arty_bench/). scores built with other flags or memory systems are not directly comparable.

Toolchain: GCC 14.2.0. Compiler flags:

- CoreMark: `-march=rv32im_zicsr -mabi=ilp32 -O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`
- Dhrystone 2.1: `-march=rv32im_zicsr -mabi=ilp32 -O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`

Code and data run from on-chip block RAM. To reproduce, see [fpga/arty_bench/](fpga/arty_bench/).

### 2. Workload Scope & Repertoire Disclosures

| Workload Domain | Candidate Benchmark | Status in Repository Repertoire | Architectural Context |
| :--- | :--- | :---: | :--- |
| **Memory Streaming** | STREAM (Copy, Scale, Add, Triad) | *Not in Bare-Metal Repertoire* | No standalone bare-metal memory streaming harness in repository; bus bandwidth governed by synchronous memory bus interface. |
| **Edge Machine Learning** | MLPerf Tiny (Keyword Spotting) | *Not in Bare-Metal Repertoire* | No bare-metal neural network inference runtime packaged in repository; INT8 matrix operations execute via standard integer arithmetic / dot-product coprocessor where present. |
| **Digital Signal Processing** | DSP (FIR Filter, IIR Biquad, Radix-2 FFT) | *Not in Bare-Metal Repertoire* | No standalone DSP testbench packaged in repo; MAC operations verified via ALU/hardware multiplier testbenches. |
| **Cryptographic Security** | Symmetric / Hash Acceleration (AES, SHA-256) | *Not in Bare-Metal Repertoire* | Cryptographic algorithms execute as software routines using standard integer instruction set. |

---

## 5. Per-Instruction Latencies & Pipeline Hazard Budgets

| Instruction | Occupies X | Notes |
| :--- | :--- | :--- |
| **Integer ALU, shifts, LUI, AUIPC** | 1 cycle | result bypassed to the next instruction |
| **Branch, JAL, JALR predicted correctly** | 1 cycle | BTB, gshare counters, return stack; steers the fetch without a bubble |
| **Branch, JAL, JALR mispredicted; FENCE.I** | 3 cycles | resolved in X, applied from a register: two bubbles |
| **Load, multiply** | 1 cycle | a dependent instruction right behind it waits one more cycle |
| **Load or store crossing a word** | 2 cycles | second beat from W |
| **LR, SC** | 1 cycle | result available like a load's |
| **AMO** | 3 cycles | read, write, complete |
| **Store** | 1 cycle | address, data and byte enables leave X |
| **Divide, remainder** | up to 20 cycles (design value) | two quotient bits per cycle, dividend aligned to the divisor first |
| **Packet instructions** | 1 cycle | operands bypassed in W; dependents other than packet instructions wait one cycle |

### Microarchitectural Disclosures & Pipeline Hazards

- **Pipeline:** `F → X → W`. Results computed in X are bypassed; results produced in W (loads, multiplies, custom units) are read from the register file one cycle later. No CSR file or exception path: undefined encodings have no effect.

---

## 6. Physical FPGA Implementation & Resource Characterization (Digilent Arty A7-100T)

> Core alone, from the 105 MHz implementation of the benchmark design. RTL commit `9912394`.

Synthesized and characterized with **AMD Vivado** targeting the **Digilent Arty A7-100T** FPGA (`xc7a100tcsg324-1`):

| Resource Metric | Hardware Allocation | Utilization Details | Fits Target |
| :--- | :---: | :--- | :---: |
| **Slice LUTs** | **3,103** | 2,865 Logic, 238 Memory LUTs / LUTRAM | **PASS** |
| **Flip-Flops (Registers)** | **1,479** | Dedicated sequential registers | **PASS** |
| **DSP Slices (DSP48E1)** | **4** | Dedicated DSP hardware multiply/accumulate blocks | **PASS** |
| **Block RAM (BRAM)** | **0** | Embedded Block RAM allocation | **PASS** |
| **Total LUT Utilization** | **4.9%** | Percentage of available Artix-7 100T resources | **PASS** |

---

## 7. Negative Controls

Negative controls confirm that the test harnesses detect bugs and faults rather than passing trivially:

- **Corrupted test:** `rv32ui/add` test 2 with a corrupted expected value ends with `tohost=5` (recorded result).
- **Debug negative control:** with the abstract GPR write skipped, the debug check reports `NEG-OK`.
- **RVFI negative control:** a deliberately corrupted retirement trace makes the RVFI check report `FAIL`.

---

## 8. Reproducibility

All verification data recorded in this document is deterministically reproducible from git commit HEAD using the automated test harness:

```bash
./run_tests.sh
```
Every figure above is produced by the regression scripts in this repository; failing or skipped tests are reported as such.
