# 3-SIPP-EN architecture tests

Runs the official RISC-V Architecture Test suite (riscv-arch-test 2.7.4, legacy
framework with in-repo reference signatures) on the RV32IM packet core.

    ./build.sh arch        # or: make arch

The suite is cloned on demand (`git clone --branch 2.7.4`) into the gitignored
`arch-test/riscv-arch-test`; a local checkout can be linked there instead. The
suite, its references and the signature compare are used unmodified. Only the
files in `target/` (model_test.h, link.ld, entry.S), the runner and
`tb/tb_three_sipp_en_arch.sv` are core-specific. The testbench instantiates
`three_sipp_en_core` with one unified 2 MB RAM at address 0 (reset PC 0) and a
tohost register at 0x2000_0000; on the tohost write it dumps the signature.

Suites run: I, M, C (the core also decodes compressed instructions).

Not run:
- privilege, Zifencei: the core has no CSR file and no exception/trap path
  (no mtvec/mepc/mcause; ecall/ebreak do not trap), which these suites need.
- A (atomics), B/Zb*: riscv-arch-test 2.7.4 has no such suite (not covered by this suite version).
- F, D, K: not implemented.

Excluded test (reported as skipped by the runner):
- C/cebreak-01: installs a machine trap handler through mtvec and expects
  c.ebreak to trap with mcause 3. The core has no trap path (ebreak only enters
  debug mode), so the test cannot run.
