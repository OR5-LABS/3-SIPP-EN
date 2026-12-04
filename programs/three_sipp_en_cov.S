// programs/three_sipp_en_cov.S — coverage closure test for 3-SIPP-EN
.section .text.init
.globl _start

_start:
    // 1. Store to DRAM (0x80001000) to hit in_dram store branch in SoC
    li t0, 0x80001000
    li t1, 0xCAFEBABE
    sw t1, 0(t0)
    lw t2, 0(t0)

    // 2. Execute Zcb compressed instructions
    li a0, 0x55AA
    // c.zext.b a0
    .short 0x9C61
    // c.sext.b a0
    .short 0x9C65
    // c.zext.h a0
    .short 0x9C69
    // c.sext.h a0
    .short 0x9C6D
    // c.not a0
    .short 0x9C75
    // c.mul a0, a1
    li a1, 3
    .short 0x9C5D

    // 3. Write 1 to tohost
    li t0, 0x20000000
    li t1, 1
    sw t1, 0(t0)

spin:
    j spin
