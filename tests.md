# Verification & Test Report — 3-SIPP-EN

**Core Identity:** 3-SIPP-EN — High-Throughput Packet-Engine SmartNIC RV32IM Core  
**Target Architecture:** `RV32IMAC + custom-0 packet instructions (PEXT, CKSUM, MSET, LPMSET, match); no Zicsr`  
**Pipeline Microarchitecture:** 3-stage single-issue in-order pipeline: F (fetch, branch prediction), X (decode, registers, ALU, branches, memory address), W (load data, multiply sum, custom units, writeback)  
**Target FPGA Platform:** Digilent Arty A7-100T (`xc7a100tcsg324-1`)  
**Verification References:** `riscv-tests` (`d11abcf`), RISC-V certification tests (`riscv-arch-test` `ff048d2`, Sail 0.17.1), random lockstep against an instruction-set model, and an RVFI trace monitor  
**Verification Harness:** Automated regression via `./run_tests.sh` (tracked in `tests/expected.txt`)  
**Status:** RTL commit `1018c9a` passes all regression scripts, 89 of 89 applicable certification tests, 15.6 million instructions of random lockstep and 62 of 62 upstream `riscv-tests` in simulation, and CoreMark and Dhrystone on the board at 105 MHz.  

---

## Test Summary

Every test run on the present core, RTL commit `1018c9a`, where no other commit is named. "Formal" means that the checked property holds for every program and memory content, up to the stated number of cycles, or without limit where it says proven.

| Test | Method | Result | Record |
| :--- | :--- | :--- | :--- |
| **Default configuration** |  |  |  |
| Smoke, debug, directed and trace scripts (`run_tests.sh`) | simulation | 4 of 4 |  |
| RISC-V architecture tests, `riscv-arch-test` `ff048d2`, Sail 0.17.1 | simulation | 89 of 89 | [verification_1018c9a.txt](verif/results/verification_1018c9a.txt) |
| Upstream `riscv-tests` `d11abcf` | simulation | 62 of 62 |  |
| Random lockstep against an instruction-set model, debug halts included | simulation | 7,200,000 instructions, 0 mismatches | [verification_1018c9a.txt](verif/results/verification_1018c9a.txt) |
| Both decoding errors of the previous release, planted one at a time | simulation | found by the lockstep and by the directed tests |  |
| Packet benchmark: checksum, and classification and routing of 64 packets | simulation | correct; 853 and 1,650 cycles |  |
| `riscv-formal`: consistency, instructions, `liveness` | formal | 77 of 77 within 10 cycles (24 for `liveness`) | [formal_1018c9a.txt](verif/results/formal_1018c9a.txt) |
| Planted bug, same formal check (commit `9912394`) | formal | found; the unmodified core passes | |
| CoreMark and Dhrystone at 105 MHz | board | validated | [results](fpga/arty_bench/results/) |
| **Compact configuration** |  |  |  |
| RISC-V architecture tests | simulation | 89 of 89 |  |
| Random lockstep | simulation | 7,200,000 instructions, 0 mismatches | [verification_1018c9a.txt](verif/results/verification_1018c9a.txt) |
| Random lockstep with 2-bit tags in the target buffer (false hits) | simulation | 1,200,000 instructions, 0 mismatches | [verification_1018c9a.txt](verif/results/verification_1018c9a.txt) |
| Upstream `riscv-tests` | simulation | 62 of 62 |  |
| Divider unit against C arithmetic (unit unchanged since commit `a402aa7`) | simulation | 4,000,676 divides, 0 wrong |  |
| Default configuration unchanged by the compact option, at commit `a402aa7` | netlist comparison | 1,821 end points, 0 different |  |
| `riscv-formal`: consistency, instructions, `liveness` | formal | 77 of 77 within 10 cycles (24 for `liveness`); divides also at 13: 4 of 4 | [formal_compact_1018c9a.txt](verif/results/formal_compact_1018c9a.txt) |
| Shared atomic comparator (units unchanged since) | formal | proven for any number of cycles | [formal_compact_units.txt](verif/results/formal_compact_units.txt) |
| Packet benchmark | simulation | same result and cycle counts as the default |  |
| CoreMark and Dhrystone at 105 MHz | board | validated | [compact](fpga/arty_bench/results/compact/) |

---

## 1. Testing Requirements & Verification Methodology

| Verification Domain | Testing Requirement | Methodology / Tool | Pass / Fail Criteria | Verification Status |
| :--- | :--- | :--- | :--- | :---: |
| **Microarchitecture** | Exact instruction decode and execution of valid instructions (no CSR file or exception path; unsupported opcodes do not trap). | Verilator RTL simulation | Self-checking programs end with their PASS verdict. | **PASS** |
| **Instruction Latency** | Cycle counts as listed in section 5. | Derived from the RTL and simulated benchmark cycle counts | n/a | **DOCUMENTED** |
| **Architectural Compliance** | Compliance with the ratified RISC-V specifications. | Upstream `riscv-tests` and the current RISC-V certification tests | Every executed test passes against the upstream reference signature (arch-test) or writes `1` to `tohost` (riscv-tests); skips and failures are listed in §3. | **PASS** |
| **Random Co-Simulation** | Same instruction stream, register writes and stores as an independent instruction-set model. | Random programs in lockstep, including self-modifying code with `FENCE.I`, and the custom instructions; the harness is not in this repository | No mismatch over at least 2.1 million instructions | **PASS** |
| **RVFI Trace Check** | Step-by-step verification of architectural register and PC updates upon retirement. | RISC-V Formal Interface (RVFI) trace monitor (simulation) | Continuous assertion over the RVFI retirement trace during simulation. Formal checks are run separately. | **PASS** |
| **In-System Run-Control** | Stop and continue without losing or repeating an instruction; access registers while halted. | `run_debug.sh`; `run_directed.sh` (halts at random moments); random co-simulation with halts | Halt, resume, GPR read/write. Not implemented: JTAG, single-step, memory access, OpenOCD/GDB. | **PASS** |
| **Negative Controls & Fault Injection** | Deliberately broken runs must be detected so the harnesses cannot pass trivially. | Directed negative-control runs (corrupted test, debug write skipped, RVFI trace check) | Each negative control is detected: the corrupted `rv32ui/add` test reports `tohost=5`, the debug negative control reports `NEG-OK`, and the RVFI negative control reports `FAIL`. This core has no trap path, so no trap-based control applies. | **PASS** |
| **FPGA Resource Characterization** | Logic utilization within platform resource budget on Xilinx Artix-7 100T. | Vivado / synthesis characterization | Synthesis utilization (LUT, FF, DSP, BRAM) fits the target device. | **PASS** |

---

## 2. Automated Regression Test Targets (`tests/expected.txt`)

The core repository includes an automated regression harness (`./run_tests.sh`) that compiles all testbenches, runs full simulation passes, and validates exit codes and PASS/FAIL verdict lines against `tests/expected.txt`:

| Test Target / Script | Testing Requirement | What It Tests | Observed Result / Values | Exit Code | Status |
| :--- | :--- | :--- | :--- | :---: | :---: |
| `build.sh` | **Core RTL Bring-Up & Smoke Assembly** | Executes bring-up program exercising ALU, control flow, register file access, and memory transactions. | 1 PASS line(s) | `0` | **PASS** |
| `run_debug.sh` | **RISC-V Debug Module Run-Control** | Halt, abstract GPR read/write and resume, with a negative control. | 2 PASS line(s) | `0` | **PASS** |
| `run_rvfi.sh` | **Formal Interface Monitor** | Step-by-step validation of architectural retirement state conforming to the RVFI specification. | 2 PASS line(s) | `0` | **PASS** |
| `run_directed.sh` | **Directed tests** | One program per defect found by random co-simulation, certification or review | 7 PASS line(s) | `0` | **PASS** |

---

## 3. RISC-V ISA and Architecture Test Suites

**Current RTL** (synchronous memory), upstream `riscv-tests` commit `d11abcf` in Verilator: 62 of 62 pass (`rv32ui`, `rv32um`, `rv32ua`, `rv32uc`, including `fence_i` with writable instruction memory). `rv32mi` does not apply: no CSRs or traps.

### Bounded formal checks (riscv-formal `c992aa6`)

RTL commit `1018c9a`: **77 of 77 checks pass** in the default configuration and **77 of 77** in the compact one, no counterexample within 10 cycles from reset (24 for `liveness`), for any program and any memory contents. Details: [formal_1018c9a.txt](verif/results/formal_1018c9a.txt), [formal_compact_1018c9a.txt](verif/results/formal_compact_1018c9a.txt).

### Certification tests (riscv-arch-test `ff048d2`, Sail 0.17.1)

RTL commit `1018c9a`, both configurations, simulation: **89 of 89 pass** (I 39, M 8, Zmmul 4, Zaamo 9, Zalrsc 2, Zca 26, Zifencei 1). The core has no CSRs, exceptions or interrupts, so no test of these is selected. Details: [verif/results/verification_1018c9a.txt](verif/results/verification_1018c9a.txt).

### Decoding errors of the previous release

Up to commit `cb7ee72` eight of the eleven 16-bit codes of Zcb, which this core does not implement, were executed, and in debug builds `EBREAK` with a non-zero `rd` or `rs1` field halted the core; both now have no effect, like every other undefined code. The directed tests `undef_rvc` and `undef_ebreak` fail on the old RTL and pass on the new one.

---

## 4. Benchmark Characterization & Measured Performance Values

### 1. Measured Benchmarks (FPGA, Arty A7-100T)

Measured on a Digilent Arty A7-100T at 105 MHz (RTL commit `1018c9a`), code and data in on-chip block RAM, GCC 14.2.0.

| Benchmark | Per MHz | At 105 MHz |
| :--- | :---: | :---: |
| **CoreMark 1.0**, `rv32im` | **3.735 CoreMark/MHz** | 392.2 CoreMark |
| **Dhrystone 2.1** (1,000,000 runs, no inlining) | **1.725 DMIPS/MHz** | 181.1 DMIPS |

CoreMark ran 5,250 iterations (13.4 s) with the unmodified EEMBC sources. Board output and timing: [fpga/arty_bench/results/](fpga/arty_bench/results/). To reproduce, see [fpga/arty_bench/](fpga/arty_bench/). Scores built with other flags or memory systems are not directly comparable.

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

> Core alone, from the 105 MHz implementation of the benchmark design. RTL commit `1018c9a`.

Synthesized and characterized with **AMD Vivado** targeting the **Digilent Arty A7-100T** FPGA (`xc7a100tcsg324-1`):

| Resource Metric | Hardware Allocation | Utilization Details | Fits Target |
| :--- | :---: | :--- | :---: |
| **Slice LUTs** | **3,153** | 2,915 Logic, 238 Memory LUTs / LUTRAM | **PASS** |
| **Flip-Flops (Registers)** | **1,486** | Dedicated sequential registers | **PASS** |
| **DSP Slices (DSP48E1)** | **4** | Dedicated DSP hardware multiply/accumulate blocks | **PASS** |
| **Block RAM (BRAM)** | **0** | Embedded Block RAM allocation | **PASS** |
| **Total LUT Utilization** | **5.0%** | Percentage of available Artix-7 100T resources | **PASS** |

---

## 7. Negative Controls

Negative controls confirm that the test harnesses detect bugs and faults rather than passing trivially:

- **Corrupted test:** `rv32ui/add` test 2 with a corrupted expected value ends with `tohost=5` (recorded result).
- **Debug negative control:** with the abstract GPR write skipped, the debug check reports `NEG-OK`.
- **RVFI negative control:** a deliberately corrupted retirement trace makes the RVFI check report `FAIL`.

---

## 8. Reproducibility

The regression in section 2 runs from this repository:

```bash
./run_tests.sh
```
The architecture tests, `riscv-tests` and `riscv-formal` come from their own repositories at the commits named above. [fpga/arty_bench/](fpga/arty_bench/) reproduces the board scores.
