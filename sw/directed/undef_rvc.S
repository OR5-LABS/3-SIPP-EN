# 16-bit codes that this core does not have must have no effect at all: the eleven codes of Zcb and
# four reserved ones. The instruction after each of them runs.
    .section .text.init, "ax"
    .globl _start
_start:
    li   s0, 0
    li   s1, 0x80000100
    li   sp, 0x80002000
    li   a2, 0x5A5A5A5A
    # c.lbu c.lhu c.lh c.sb c.sh, c.zext.b c.sext.b c.zext.h c.sext.h c.not c.mul; then
    # c.addi4spn with 0, c.lui with 0, c.addi16sp with 0, c.lwsp to x0
    .irp code, 0x810c, 0x850c, 0x854c, 0x890c, 0x8d0c, 0x9de1, 0x9de5, 0x9de9, 0x9ded, 0x9df5, 0x9dc9, 0x0004, 0x6581, 0x6101, 0x4002
    mv   a0, s1
    li   a1, 0x1234F6F5
    sw   a2, 0(s1)
    .half \code
    addi s0, s0, 1
    li   t0, 0x1234F6F5
    bne  a1, t0, fail          # register changed
    bne  a0, s1, fail
    li   t0, 0x80002000
    bne  sp, t0, fail
    lw   t1, 0(s1)
    bne  t1, a2, fail          # memory changed
    .endr
    li   t0, 15
    bne  s0, t0, fail          # an instruction was skipped
    li   a0, 1
    j    done
fail:
    li   a0, 2
done:
    li   t6, 0x20000000
    sw   a0, 0(t6)
1:  j    1b
