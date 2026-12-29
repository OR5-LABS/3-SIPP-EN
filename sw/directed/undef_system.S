# No exception path and no CSRs: ECALL, EBREAK (without debug), MRET, WFI, these with a register field that is
# not zero, and CSR instructions have no effect. The instruction after each of them runs.
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    li   s0, 0
    .irp code, 0x00000073, 0x00100073, 0x30200073, 0x10500073, 0x000000f3, 0x00008073, 0x001000f3, 0x00108073, 0x302000f3, 0x30208073, 0x105000f3, 0x10508073, 0x340090f3, 0x3400a0f3, 0xb00020f3
    li   ra, 0x1234
    .word \code
    addi s0, s0, 1
    li   t0, 0x1234
    bne  ra, t0, fail
    .endr
    li   t0, 15
    bne  s0, t0, fail
    li   a0, 1
    j    done
fail:
    li   a0, 2
done:
    li   t6, 0x20000000
    sw   a0, 0(t6)
1:  j    1b
