# MATCH and LPM against a software model: 300 random table updates, each followed at once
# by both lookups. Prefixes, lengths and keys come from small sets, so several slots match
# at the same time and equal lengths are common.
    .section .text.init, "ax"
    .globl _start
    .macro RND                      # s0 = next pseudo-random number (xorshift)
    slli t0, s0, 13
    xor  s0, s0, t0
    srli t0, s0, 17
    xor  s0, s0, t0
    slli t0, s0, 5
    xor  s0, s0, t0
    .endm
    .macro SLOT n                   # update slot n, look up in the next instructions
    .insn r 0x0B, 4, \n, a5, a0, a1 # LPMSET
    .insn r 0x0B, 5, 0, a6, a2, x0  # LPM
    .insn r 0x0B, 2, \n, x0, a3, a4 # MSET
    .insn r 0x0B, 3, 0, a7, s4, x0  # MATCH
    j    model
    .endm
_start:
    li   s0, 0x1234567
    li   s1, 0x80000000             # model: 4 x {valid, prefix, length, next hop, key, action}
    li   s2, 300
    li   s3, 0xC0A80000
    mv   t1, s1
    addi t2, s1, 128
1:  sw   x0, 0(t1)
    addi t1, t1, 4
    bne  t1, t2, 1b
loop:
    RND
    andi s5, s0, 3                  # slot
    srli t1, s0, 2
    andi t1, t1, 7
    slli t1, t1, 14
    xor  a0, s3, t1                 # prefix
    srli t1, s0, 8
    andi t1, t1, 7
    la   t2, lens
    add  t2, t2, t1
    lbu  s6, 0(t2)                  # length
    srli a4, s0, 16                 # next hop, action
    slli t1, a4, 16
    or   a1, t1, s6
    srli a3, s0, 11
    andi a3, a3, 3                  # key
    RND
    andi t1, s0, 7
    slli t1, t1, 14
    xor  a2, s3, t1
    srli t1, s0, 3
    andi t1, t1, 1
    xor  a2, a2, t1                 # address
    srli s4, s0, 9
    andi s4, s4, 3                  # looked-up key
    beqz s5, 10f
    li   t1, 1
    beq  s5, t1, 11f
    li   t1, 2
    beq  s5, t1, 12f
    SLOT 3
10: SLOT 0
11: SLOT 1
12: SLOT 2
model:
    bne  a5, s5, fail               # LPMSET returns the slot
    slli t1, s5, 5
    add  t1, t1, s1
    li   t2, 32
    bleu s6, t2, 1f
    mv   s6, t2                     # lengths above 32 count as 32
1:  li   t2, 1
    sw   t2, 0(t1)
    sw   a0, 4(t1)
    sw   s6, 8(t1)
    sw   a4, 12(t1)
    sw   a3, 16(t1)
    li   s7, 0                      # expected LPM
    li   s8, 0                      # expected MATCH
    li   s9, -1                     # best length
    mv   t1, s1
    li   t6, 4
2:  lw   t2, 0(t1)
    beqz t2, 5f
    lw   t2, 12(t1)
    li   t3, 0x10000
    or   t2, t2, t3
    lw   t3, 16(t1)
    bne  t3, s4, 3f
    bnez s8, 3f                     # the lowest slot wins
    mv   s8, t2
3:  lw   t3, 8(t1)
    beqz t3, 4f                     # length 0 matches everything
    lw   t4, 4(t1)
    xor  t4, t4, a2
    li   t5, 32
    sub  t5, t5, t3
    srl  t4, t4, t5
    bnez t4, 5f
4:  ble  t3, s9, 5f                 # longest wins, the lowest slot on a tie
    mv   s9, t3
    mv   s7, t2
5:  addi t1, t1, 32
    addi t6, t6, -1
    bnez t6, 2b
    bne  a6, s7, fail
    bne  a7, s8, fail
    addi s2, s2, -1
    beqz s2, pass
    j    loop
pass:
    li   a0, 1
    j    done
fail:
    li   a0, 2
done:
    li   t6, 0x20000000
    sw   a0, 0(t6)
1:  j    1b
lens: .byte 0, 14, 15, 16, 16, 17, 32, 40
