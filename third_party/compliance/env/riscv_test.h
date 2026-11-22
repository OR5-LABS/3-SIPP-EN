// Bare-metal (machine-mode) environment for the official riscv-tests ISA suite
// on the 3-SIPP-EN SoC. It replaces the upstream riscv-tests env/p, which needs a
// trap vector, mstatus/mepc/mcause and an ECALL-based exit path; 3-SIPP-EN has no
// CSR file and no exception path at all (see rtl/three_sipp_en_core.sv), so the tests
// report their result by storing directly to the SoC's tohost register.
//
//   PASS -> store 1            to 0x2000_0000   (tb/tb_three_sipp_en_isa.sv prints PASS)
//   FAIL -> store (TESTNUM<<1)|1 to 0x2000_0000 (the TB decodes the test number)
//
// There is deliberately no trap handler here: 3-SIPP-EN cannot take a trap, so an
// unexpected exception cannot be caught and reported. Tests whose *purpose* is
// to take a trap are listed as SKIP in run_isa.sh with that reason.
//
// Everything links contiguously at 0x0 into one unified memory (see link.ld).
#ifndef _ENV_THREE_SIPP_EN_TEST_H
#define _ENV_THREE_SIPP_EN_TEST_H

#define TESTNUM gp

// ISA selectors used as bare leading tokens in the test bodies. 3-SIPP-EN executes
// everything in machine mode, which can run the U-mode test code, so these are
// no-ops here.
#define RVTEST_RV32U
#define RVTEST_RV64U
#define RVTEST_RV32M
#define RVTEST_RV64M
#define RVTEST_RV32S
#define RVTEST_RV64S
#define RVTEST_RV32UF
#define RVTEST_RV64UF

#define RVTEST_CODE_BEGIN          \
        .section .text.init;       \
        .align 6;                  \
        .globl _start;             \
_start:

#define RVTEST_CODE_END

#define RVTEST_PASS                \
        li   t1, 0x20000000;       \
        li   t2, 1;                \
        sw   t2, 0(t1);            \
1:      j    1b;

#define RVTEST_FAIL                \
        li   t1, 0x20000000;       \
        slli t2, TESTNUM, 1;       \
        ori  t2, t2, 1;            \
        sw   t2, 0(t1);            \
1:      j    1b;

#define RVTEST_DATA_BEGIN .align 4; .global begin_signature; begin_signature:
#define RVTEST_DATA_END   .align 4; .global end_signature;   end_signature:

#endif
