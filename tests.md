# Test Results

Full pass/fail results for all verification suites. Recorded against **Verilator 5.020** and **RISC-V GCC 13.2**. The regression output is also captured in `tests/expected.txt` and checked by `./run_tests.sh`.

---

## Simulation & RTL Tests

| Test | What it checks | Result |
| :--- | :--- | :---: |
| `build.sh` | SmartNIC smoke test: integer execution, multiplier/divider, custom packet engine (`PEXT`, `CKSUM`) | **PASS** |
| `run_debug.sh` | Direct Debug Module: halt, abstract GPR read/write, resume, plus negative control (`DEBUG: NEG-OK`) | **PASS** |
| `run_rvfi.sh` | RISC-V Formal Interface trace invariants checked over smoke program, plus negative control (`RVFI: FAIL` caught) | **PASS** |
| `run_isa.sh` | Official riscv-tests ISA suites for RV32IM, RV32A, and RV32C, plus negative control | **60/77 PASS (17 skipped)** |

---

## RISC-V Architectural Compliance (ISA Suites)

Run with `make isa` or `./run_isa.sh`. Uses official upstream `riscv-tests` sources running in 3-SIPP-EN's unified memory configuration (`DRAM_BASE=0`).

| Suite | Scope | Tests | Result |
| :--- | :--- | :---: | :---: |
| **rv32ui** | Base integer instruction suite (includes `ma_data`, misaligned accesses) | 42 | **41/42 PASS** (1 skipped) |
| **rv32um** | Hardware multiplication & division suite | 8 | **8/8 PASS** |
| **rv32ua** | Atomic memory operations (`LR.W`, `SC.W`, AMOs executed natively) | 10 | **10/10 PASS** |
| **rv32uc** | Compressed instruction suite (`rvc` executed natively) | 1 | **1/1 PASS** |
| **rv32mi** | Machine-mode privileged and CSR suite | 16 | **0/16 SKIPPED** (16 skipped) |
| **Total** | | **77** | **60 PASS, 17 SKIPPED (0 FAIL)** |

### Skipped Tests & Architectural Reasons

| Test | Architectural Reason |
| :--- | :--- |
| `rv32ui/fence_i` | Requires writable instruction memory and `Zifencei`; self-modifying code is not supported |
| all 16 `rv32mi` tests | 3-SIPP-EN is a dedicated packet engine with no CSR file, no privilege modes, and no exception/trap path |

### Negative Control Verification

`run_isa.sh` rebuilds `rv32ui/add` with test 2's expected sum corrupted:
- Injected defect: test 2 expected sum corrupted (`0 + 0 = 1`).
- Verification: core reports `[ISA] FAIL riscv-tests test 2`.

---

## Benchmark Results

Measured in Verilator simulation at a 100 MHz equivalent clock.

### CoreMark

| Metric | Value |
| :--- | :--- |
| Iterations run | 10 |
| Cycles per iteration | 372,663 |
| Total simulation cycles | 3,726,639 |
| Iterations/sec (at 100 MHz) | 268 |
| **CoreMark/MHz** | **2.68** |
| Verification | **Correct operation validated** |
| Verdict | **PASS** (`tohost = 1`) |

### Dhrystone 2.1

| Metric | Value |
| :--- | :--- |
| Iterations run | 1,000 |
| Cycles per iteration | 555 |
| Dhrystones/sec (at 50 MHz) | 90,087 |
| DMIPS (at 50 MHz) | 51.27 |
| **DMIPS/MHz** | **1.025** |
| Verification | **Execution ends, all global variable checks PASS** |
| Verdict | **PASS** (`tohost = 1`) |
