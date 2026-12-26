# This core has no exception path: undefined encodings must have no effect at all.
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    li   a1, 0x80000100
    li   a2, 0x5A5A5A5A
    sw   a2, 0(a1)
    li   a3, 0x1234
    .word 0x0005b683        # load with undefined width 3
    .word 0x0005e683        # load with undefined width 6
    .word 0x0005f683        # load with undefined width 7
    .word 0x00c5b023        # store with undefined width 3
    .word 0x00c5c023        # store with undefined width 4
    .word 0x00c5d023        # store with undefined width 5
    .word 0x00c5e023        # store with undefined width 6
    .word 0x00c5f023        # store with undefined width 7
    .word 0x00c5e68b        # custom-0 funct3=6
    .word 0x00c5f68b        # custom-0 funct3=7
    .word 0x20c5a6b3        # SH1ADD (Zba is not implemented)
    li   t0, 0x1234
    bne  a3, t0, fail
    lw   t1, 0(a1)
    bne  t1, a2, fail
pass:
    li   a0, 1
    j    done
fail:
    li   a0, 2
done:
    li   t6, 0x20000000
    sw   a0, 0(t6)
1:  j    1b
