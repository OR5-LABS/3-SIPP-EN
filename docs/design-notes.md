# 3-SIPP-EN

**RV32IMAC core with packet-processing instructions**. Part of the OR5 core family.

[![CI](https://github.com/OR5-LABS/3-SIPP-EN/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/3-SIPP-EN/actions/workflows/ci.yml)

> **Status:** runs CoreMark and Dhrystone on an Arty A7-100T and passes 89 of 89 applicable RISC-V architecture tests; results are in [tests.md](../tests.md).

## Purpose

The family's networking core: packet instructions inside a small in-order pipeline.

| | |
|---|---|
| ISA | RV32IMAC + packet-engine instructions |
| Specialty | Packet header processing. |
| License | MIT |

## Microarchitecture

- 3-stage in-order pipeline: F, X (decode and execute), W.
- A result register (B) follows W and drives the register-file write, so an instruction retires one cycle after W. ALU results have no use delay (bypassed from W and B); loads and multiplies have one cycle; the packet units have one cycle of use delay, none into another packet instruction.
- Branch predictor: 128-entry two-way BTB, 256-entry gshare, 8-entry return stack. A misprediction costs two cycles.
- Divider: two quotient bits per cycle after aligning the dividend, so small quotients finish early.
- Packet units in W, with bypassed operands; the exact-match and the longest-prefix table have four entries each.
- `ECALL`, `MRET`, `WFI`, CSR instructions and undefined codes, among them the 16-bit codes of Zcb, retire without effect. `EBREAK` (with zero `rd` and `rs1`) halts the core in debug builds.
- `COMPACT=1` builds a smaller version with the same instructions; see `compact.md`.

## Packet instructions

- **`PEXT`:** `rs1` holds network byte 0 in bits 31:24; with `funct7[2]` = 1 it holds it in bits 7:0, as after `LW`. Bytes past the word read as 0.
- **`CKSUM`:** the carry out of bit 31 is added too, so `rd` can be fed back as `rs1` to sum a header.
- **`MATCH`:** if several entries match, the lowest entry wins. The result has the hit flag in bit 16 and the action in bits 15:0.
- **`LPM`:** the longest prefix wins, the lowest entry if two are equally long. The result has the hit flag in bit 16 and the next hop in bits 15:0. Prefix lengths above 32 count as 32.
- **Reset** clears all entries.

## Instruction timing

Default configuration. X is the execute stage.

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

## Build and test

Requirements: Verilator 5, Python 3, and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. `riscv64-unknown-elf-gcc` (Ubuntu package `gcc-riscv64-unknown-elf`) is found under its own name too; the board firmware scripts need `riscv-none-elf-gcc`.

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change
```

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline, because most testbenches end with `$finish` and exit 0 even on failure. Some tests include deliberate negative controls, so a baseline can contain expected FAIL lines.

## Vendored dependencies

- `shared/three_sipp_esr/rtl/` is a copy of an older 3-SIPP-ESR. This core uses its package, register file, compressed-instruction expander and immediate generator.
- Common test programs, linker script and `bin2hex.py` of the family are in `shared/sw/`.

## The OR5 family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](../LICENSE).
