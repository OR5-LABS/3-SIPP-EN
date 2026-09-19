# Setu

**Packet-processing (SmartNIC-class) RV32IM core**. Part of the OR5 Labs AstraV core family.

[![CI](https://github.com/OR5-LABS/setu/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/setu/actions/workflows/ci.yml)

> **Status: research prototype.** It builds, passes its own self-checking simulations, and passes the user-mode suites of the official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) ISA suite (see [Test status](#test-status) and [ISA test results](#isa-test-results)). It has not been through RISCOF architectural compliance testing, formal verification or silicon, it implements no CSRs and no trap path, and it is not production-ready.

## Purpose

The family's networking core: a packet engine alongside a small in-order pipeline.

| | |
|---|---|
| ISA | RV32IM base, plus the RV32 A (LR/SC/AMO) and C (compressed) instructions, plus packet-engine instructions in custom-0 |
| Specialty | Packet header processing. |
| License | MIT |

The pipeline decodes and executes the A and C instructions and passes the official `rv32ua` and `rv32uc` suites, but the core claims RV32IM: A and C are not advertised as supported extensions. There is **no CSR file and no exception path** — see [Known limitations](#known-limitations).

## Microarchitecture

- 3-stage in-order pipeline: Fetch, Decode+Execute (with EX→DX forwarding), Writeback.
- Packet engine computed in the DX stage alongside the ALU.
- Hardware misaligned load/store (a boundary-crossing access takes a second memory beat); the official `rv32ui/ma_data` test passes.

## Build and test

Requirements: Icarus Verilog 12, Python 3, and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change

./build.sh                 # SmartNIC/packet-engine smoke on the Setu SoC
./run_debug.sh             # Debug-Module self-check + its negative control
./run_rvfi.sh              # RVFI invariants on the smoke + its negative control
./run_isa.sh               # official riscv-tests ISA suites
```

Every script exits non-zero if its testbench reports FAIL, TIMEOUT or no verdict at all, if the simulator exits non-zero, or if the build did not produce a simulation binary. The testbenches end with `$finish` and so exit 0 whatever the verdict, so the scripts inspect the verdict lines themselves. `run_debug.sh` and `run_rvfi.sh` additionally run their deliberate negative controls and exit non-zero unless each control *still fails as designed*; `run_isa.sh` does the same with a corrupted copy of `rv32ui/add`.

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline. Because the negative controls run on every invocation, a baseline can contain expected FAIL lines (`run_rvfi.sh` records two).

## Test status

Recorded with `./run_tests.sh` in an Ubuntu 24.04 container (Icarus Verilog 12, GCC 13.2 for RISC-V) on 20 September 2026.

| Script | Exit | PASS lines | FAIL lines | Result |
|---|---|---|---|---|
| `build.sh` | 0 | 1 | 0 | Pass (baseline) |
| `run_debug.sh` | 0 | 2 | 0 | Pass (baseline) |
| `run_isa.sh` | 0 | 60 | 0 | Pass (baseline) |
| `run_rvfi.sh` | 0 | 2 | 2 | Pass (baseline; the 2 FAIL lines are the negative control firing as designed) |

## ISA test results

`./run_isa.sh` builds the official riscv-tests sources vendored in
`third_party/compliance/riscv-tests/` and runs them on the unmodified
`setu_soc`/`setu_core` through `tb/tb_setu_isa.sv`. Result of the run recorded
above: **60 passed, 0 failed, 17 skipped of 77**.

| Suite | Passed | Failed | Skipped | Notes |
|---|---|---|---|---|
| `rv32ui` | 41 | 0 | 1 | `fence_i` skipped |
| `rv32um` | 8 | 0 | 0 | |
| `rv32ua` | 10 | 0 | 0 | not a claimed extension; run because the core implements LR/SC/AMO |
| `rv32uc` | 1 | 0 | 0 | not a claimed extension; run because the core implements RVC |
| `rv32mi` | 0 | 0 | 16 | every test skipped |

Skipped tests, with the reason `run_isa.sh` prints for each:

- `rv32ui/fence_i` — needs Zifencei and writable instruction memory. `setu_core` does not implement `FENCE.I`, and `setu_soc`'s data port cannot write the instruction memory, so self-modifying code cannot work. Built with `_zifencei` it reports riscv-tests test 2 failing.
- all 16 `rv32mi` tests (`breakpoint`, `csr`, `illegal`, `instret_overflow`, `lh-misaligned`, `lw-misaligned`, `ma_addr`, `ma_fetch`, `mcsr`, `pmpaddr`, `sbreak`, `scall`, `shamt`, `sh-misaligned`, `sw-misaligned`, `zicntr`) — `setu_core` has no CSR file and no exception path, so these tests cannot trap and a "pass" from them would be meaningless.

`run_isa.sh` ends with a negative control: a copy of `rv32ui/add` whose test 2
expectation is corrupted must be reported by the core as test 2 failing. If it
is not, the script fails — that is what rules out a harness that never really
executed the test bodies.

## Known limitations

- **No CSRs and no trap path.** `setu_core` decodes the SYSTEM opcode but implements no CSR file, no `mtvec`/`mepc`/`mcause`, no exception or interrupt path and no privilege modes. CSR instructions, `ECALL` and `EBREAK` retire as no-ops and do not write `rd`, and `rvfi_trap` is tied to 0. The machine-mode suite (`rv32mi`) is therefore skipped in full. An earlier revision of this README listed "Zicsr" as supported; that claim was wrong and has been removed.
- **No `FENCE.I`.** `FENCE` and `FENCE.I` are not implemented, and the SoC's instruction memory cannot be written from the data port, so self-modifying code is not supported (`rv32ui/fence_i` is skipped).
- The RVFI port reports misaligned two-beat and AMO accesses from their first beat only (documented in `rtl/setu_core.sv`).
- No network MAC/PHY interface is included.
- No riscv-arch-test (RISCOF) results, riscv-formal proofs, coverage data, FPGA timing closure or ASIC results are published yet. The RVFI checks in `run_rvfi.sh` are simulation assertions on one program, not formal proofs.

## Vendored dependencies

- Stateless datapath leaf cells from the AstraV-era Gandiva (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/gandiva/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/gandiva](https://github.com/OR5-LABS/gandiva).
- Common test programs, linker script and `bin2hex.py` from the AstraV tree are vendored in `shared/sw/`.
- A subset of the official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) ISA sources is vendored unmodified in `third_party/compliance/riscv-tests/`, with its upstream BSD `LICENSE`. The bare-metal environment beside it in `third_party/compliance/env/` is Setu-specific and is not upstream; see [`third_party/compliance/README.md`](third_party/compliance/README.md).

## Design notes

The original author notes are in [`docs/design-notes.md`](docs/design-notes.md). They have not been re-verified; where they disagree with this README, this README and the tests are authoritative.

## The AstraV family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
