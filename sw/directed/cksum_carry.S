# CKSUM must not lose the carry out of bit 31: ones'-complement sum of the halfwords
# FFFF + FFFF + FFFF (running sum 0xFFFF, next word 0xFFFFFFFF) is 0xFFFF.
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    li   a1, 0xFFFF
    li   a2, 0xFFFFFFFF
    .insn r 0x0b, 1, 0, a3, a1, a2      # cksum a3, a1, a2
    li   a4, 0xFFFF
    li   a0, 2
    bne  a3, a4, 1f
    li   a1, 0x8001                     # 8001 + FFFF + 8000 = 0x20000 -> 0002
    li   a2, 0xFFFF8000
    .insn r 0x0b, 1, 0, a3, a1, a2
    li   a4, 0x0002
    bne  a3, a4, 1f
    li   a0, 1
1:  li   t0, 0x20000000
    sw   a0, 0(t0)
2:  j    2b
