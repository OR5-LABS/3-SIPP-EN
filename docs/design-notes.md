<p align="center"><a href="https://or5.org"><img src="assets/or5-logo.png" alt="OR5 Labs" width="120"></a></p>

# 3-SIPP-EN

**Packet-processing (SmartNIC-class) RV32IM core**. Part of the OR5 Labs OR5 core family.

[![CI](https://github.com/OR5-LABS/three_sipp_en/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/three_sipp_en/actions/workflows/ci.yml)

> **Status:** runs CoreMark and Dhrystone on an Arty A7-100T and passes the RISC-V certification tests that apply to it; results are in [tests.md](../tests.md).

## Purpose

The family's networking core: a packet engine alongside a small in-order pipeline.

| | |
|---|---|
| ISA | RV32IMAC + packet-engine instructions (no Zicsr) |
| Specialty | Packet header processing. |
| License | MIT |

## Microarchitecture

- 3-stage in-order pipeline: F, X (decode and execute), W.
- A result register (B) follows W and drives the register-file write, so an instruction retires one cycle after W. ALU results have no use delay (bypassed from W and B); loads and multiplies have one cycle; the packet units have one cycle of use delay.
- Branch predictor: 128-entry two-way BTB, 256-entry gshare, 8-entry return stack. A misprediction costs two cycles.
- Divider: two quotient bits per cycle after aligning the dividend, so small quotients finish early.
- Packet units in W, with bypassed operands.
- No exceptions: codes that are not instructions of this core have no effect, among them the 16-bit codes of Zcb. `ECALL`, `MRET`, `WFI` and CSR instructions have none either. `EBREAK` (with zero `rd` and `rs1`) halts the core in debug builds only.
- `COMPACT=1` builds a smaller version with the same instructions; see `compact.md`.

## Build and test

Requirements: Verilator 5, Python 3, and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change
```

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline, because most testbenches end with `$finish` and exit 0 even on failure. Some tests include deliberate negative controls, so a baseline can contain expected FAIL lines.

## Test status

Expected results, checked by `run_tests.sh` (FAIL lines are deliberate negative controls):

| Script | Exit | PASS lines | FAIL lines |
|---|---|---|---|
| `build.sh` | 0 | 1 | 0 |
| `run_debug.sh` | 0 | 2 | 0 |
| `run_rvfi.sh` | 0 | 2 | 2 |
| `run_directed.sh` | 0 | 7 | 0 |

## Known limitations

- No network MAC/PHY interface is included.

## Vendored dependencies

- Stateless datapath leaf cells from the OR5-era Three-SIPP-ESR (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/three_sipp_esr/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/three_sipp_esr](https://github.com/OR5-LABS/three_sipp_esr).
- Common test programs, linker script and `bin2hex.py` from the OR5 tree are vendored in `shared/sw/`.

## The OR5 family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](../LICENSE).
