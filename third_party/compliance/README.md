# Vendored riscv-tests (subset) for 3-SIPP-EN

`riscv-tests/` holds an unmodified subset of the official RISC-V ISA test
sources from <https://github.com/riscv-software-src/riscv-tests>, together with
their upstream `LICENSE` (3-clause BSD, Regents of the University of
California). Only the files `run_isa.sh` actually builds or lists are vendored:

| Path | Contents |
|---|---|
| `riscv-tests/isa/rv32ui/`, `rv32um/`, `rv32ua/`, `rv32uc/` | the RV32 wrappers `run_isa.sh` compiles |
| `riscv-tests/isa/rv64ui/`, `rv64um/`, `rv64ua/`, `rv64uc/` | the shared test bodies those wrappers `#include` |
| `riscv-tests/isa/rv32mi/`, `rv64mi/`, `rv64si/` | the machine-mode suite, vendored so `run_isa.sh` can enumerate and report every one of its tests as SKIP rather than dropping them silently |
| `riscv-tests/isa/macros/scalar/test_macros.h` | the `TEST_*` macros the bodies use |

Nothing under `riscv-tests/` is modified.

`env/` is **not** upstream. It is a 3-SIPP-EN-specific replacement for the upstream
`env/p` environment, written for this SoC:

- `link.ld` puts `.text.init`, `.text`, `.rodata`, `.data` and `.bss`
  contiguously at `0x0`, which is where `three_sipp_en_core` resets its PC.
- `riscv_test.h` reports results by storing to the SoC's tohost register at
  `0x2000_0000` (`1` = pass, `(TESTNUM<<1)|1` = fail) instead of using the
  upstream ECALL-to-`mtvec` exit path, because 3-SIPP-EN has no CSR file and no
  exception path.

`tb/tb_three_sipp_en_isa.sv` runs the images on the unmodified `three_sipp_en_soc`/`three_sipp_en_core`,
with the SoC's `DRAM_BASE` parameter set to `0` so its 32 KiB instruction
memory and 32 KiB data memory overlay one unified read/write memory at `0x0`,
as the riscv-tests sources expect.
