# three_sipp_en_smoke.S — functional self-check for the DISTINCT 3-SIPP-EN packet-plane core.
#
# 3-SIPP-EN is a from-scratch 3-stage RV32IM pipeline (NOT three_sipp_esr_core) whose
# EXECUTE datapath natively runs two custom-0 (0x0B) packet instructions:
#
#   PEXT  rd, rs1, rs2   (funct3=0, funct7=width-1)
#         big-endian header byte-field extract: pull `width` bytes (1..4)
#         starting at byte offset rs2[1:0] out of the network-order word rs1,
#         return as a host-endian zero-extended integer.
#
#   CKSUM rd, rs1, rs2   (funct3=1)
#         ones'-complement Internet checksum step: rd = fold16(rs1 + rs2),
#         with end-around carry. Feed rd back as rs1 to accumulate a header.
#
# Every check branches to `fail` (stores 2 to tohost) on mismatch; only if ALL
# checks hold does it store 1 (PASS).  tohost: store 1 -> PASS, 2 -> FAIL.
#
# Coverage:
#   (A) RV32IM arithmetic (add/sub/mul/div/and/or/shift)
#   (B) control flow (taken + not-taken branch, jal/jalr)
#   (C) load/store round-trip through DRAM (byte + word)
#   (D) SPECIALTY: PEXT header-field extract (hand-computed)
#   (E) SPECIALTY: CKSUM ones'-complement checksum step (hand-computed)

    .section .text.init, "ax"
    .globl _start

# ---- packet-instruction helper macros (custom-0 = 0x0B) --------------------
    # PEXT: funct3=0, funct7 = width-1 (1..4 bytes)
    .macro PEXT rd, rs1, rs2, width
    .insn r 0x0b, 0, (\width - 1), \rd, \rs1, \rs2
    .endm
    # CKSUM: funct3=1, funct7=0
    .macro CKSUM rd, rs1, rs2
    .insn r 0x0b, 1, 0, \rd, \rs1, \rs2
    .endm
    # MSET: funct3=2, funct7 = slot (0..3); install {key=rs1, action=rs2}
    .macro MSET rd, rs1, rs2, slot
    .insn r 0x0b, 2, \slot, \rd, \rs1, \rs2
    .endm
    # MATCH: funct3=3, funct7=0; rd = hit ? (0x10000 | action) : 0
    .macro MATCH rd, rs1, rs2
    .insn r 0x0b, 3, 0, \rd, \rs1, \rs2
    .endm
    # LPMSET: funct3=4, funct7 = slot (0..3); install route
    #   prefix=rs1, plen=rs2[5:0], nexthop=rs2[31:16]
    .macro LPMSET rd, rs1, rs2, slot
    .insn r 0x0b, 4, \slot, \rd, \rs1, \rs2
    .endm
    # LPM: funct3=5, funct7=0; longest-prefix lookup of key rs1
    #   rd = hit ? (0x10000 | nexthop) : 0
    .macro LPM rd, rs1, rs2
    .insn r 0x0b, 5, 0, \rd, \rs1, \rs2
    .endm

_start:
    li   sp, 0x80008000
    li   s0, 0x80000000        # DRAM base (scratch for load/store round-trip)

    # ============================================================
    # (A) RV32IM ARITHMETIC SELF-CHECKS
    # ============================================================
    li   a1, 100
    li   a2, 23
    add  a3, a1, a2            # 123
    li   a4, 123
    bne  a3, a4, fail

    sub  a3, a1, a2            # 77
    li   a4, 77
    bne  a3, a4, fail

    li   a1, 7
    li   a2, 6
    mul  a3, a1, a2            # 42
    addi a3, a3, 5             # 47
    li   a4, 47
    bne  a3, a4, fail

    li   a1, 100
    li   a2, 7
    div  a3, a1, a2            # 14
    li   a4, 14
    bne  a3, a4, fail
    rem  a3, a1, a2            # 2
    li   a4, 2
    bne  a3, a4, fail

    li   a1, 0xF0F0F0F0
    li   a2, 0x0FF00FF0
    and  a3, a1, a2            # 0x00F000F0
    li   a4, 0x00F000F0
    bne  a3, a4, fail
    or   a3, a1, a2            # 0xFFF0FFF0
    li   a4, 0xFFF0FFF0
    bne  a3, a4, fail

    li   a1, 1
    sll  a3, a1, 8             # 0x100
    li   a4, 0x100
    bne  a3, a4, fail
    li   a1, 0x8000
    srli a3, a1, 4             # 0x800
    li   a4, 0x800
    bne  a3, a4, fail

    # ============================================================
    # (B) CONTROL FLOW: taken + not-taken branch, plus jal/jalr
    # ============================================================
    li   a1, 5
    li   a2, 5
    beq  a1, a2, taken_ok
    j    fail
taken_ok:
    li   a2, 6
    beq  a1, a2, fail          # must NOT be taken

    jal  ra, subr              # jal/jalr round-trip
    li   a4, 0xABCD
    bne  a0, a4, fail
    j    after_sub
subr:
    li   a0, 0xABCD
    jr   ra
after_sub:

    # ============================================================
    # (C) LOAD / STORE ROUND-TRIP through DRAM
    # ============================================================
    li   a1, 0xDEADBEEF
    sw   a1, 0(s0)
    lw   a3, 0(s0)
    bne  a3, a1, fail

    li   a1, 0xA5
    sb   a1, 4(s0)
    lbu  a3, 4(s0)
    li   a4, 0xA5
    bne  a3, a4, fail

    # ============================================================
    # (D) SPECIALTY: PEXT big-endian header byte-field extract
    #     header word = 0x08004500  (network bytes: 08 00 45 00)
    # ============================================================
    li   s1, 0x08004500        # a big-endian IPv4/Ethernet-ish header word

    # width=2, offset=0 -> {b0,b1} = 0x0800  (EtherType)
    li   a2, 0
    PEXT a3, s1, a2, 2
    li   a4, 0x0800
    bne  a3, a4, fail

    # width=1, offset=2 -> {b2} = 0x45  (IP version+IHL byte)
    li   a2, 2
    PEXT a3, s1, a2, 1
    li   a4, 0x45
    bne  a3, a4, fail

    # width=2, offset=2 -> {b2,b3} = 0x4500
    li   a2, 2
    PEXT a3, s1, a2, 2
    li   a4, 0x4500
    bne  a3, a4, fail

    # width=4, offset=0 -> whole word, host-endian view = 0x08004500
    li   a2, 0
    PEXT a3, s1, a2, 4
    li   a4, 0x08004500
    bne  a3, a4, fail

    # second header word to exercise nonzero low bytes
    #   0x1F90D431 (network bytes: 1F 90 D4 31), L4 ports
    li   s1, 0x1F90D431
    li   a2, 0
    PEXT a3, s1, a2, 2         # srcport = 0x1F90
    li   a4, 0x1F90
    bne  a3, a4, fail
    li   a2, 2
    PEXT a3, s1, a2, 2         # dstport = 0xD431
    li   a4, 0xD431
    bne  a3, a4, fail

    # ============================================================
    # (E) SPECIALTY: CKSUM ones'-complement checksum step
    #   accumulate 0x0800 + 0x4500 + 0xF000 into a running 16-bit sum:
    #     acc0 = 0
    #     acc1 = fold(0      + 0x0800) = 0x0800
    #     acc2 = fold(0x0800 + 0x4500) = 0x4D00
    #     acc3 = fold(0x4D00 + 0xF000) = fold(0x13D00) = 0x3D00+1 = 0x3D01
    # ============================================================
    li   a3, 0                 # running accumulator
    li   a2, 0x0800
    CKSUM a3, a3, a2           # -> 0x0800
    li   a4, 0x0800
    bne  a3, a4, fail

    li   a2, 0x4500
    CKSUM a3, a3, a2           # -> 0x4D00
    li   a4, 0x4D00
    bne  a3, a4, fail

    li   a2, 0xF000
    CKSUM a3, a3, a2           # -> 0x3D01 (end-around carry)
    li   a4, 0x3D01
    bne  a3, a4, fail

    # end-around-carry corner: fold(0xFFFF + 0xFFFF) = fold(0x1FFFE) = 0xFFFF
    li   a1, 0xFFFF
    CKSUM a3, a1, a1
    li   a4, 0xFFFF
    bne  a3, a4, fail

    # double-fold corner: fold(0xFFFF + 0x0002) = fold(0x10001) = 0x0002
    li   a1, 0xFFFF
    li   a2, 0x0002
    CKSUM a3, a1, a2
    li   a4, 0x0002
    bne  a3, a4, fail

    # ============================================================
    # (F) SPECIALTY: MATCH-ACTION TABLE (P4 exact-match table)
    #     Install 3 rules classifying an EtherType/port key -> action,
    #     then look up hits and a miss.
    #       slot0: key 0x0800 (IPv4)  -> action 0x0011 (forward-to-port-0x11)
    #       slot1: key 0x86DD (IPv6)  -> action 0x0022
    #       slot2: key 0x0806 (ARP)   -> action 0x00FF (punt-to-CPU)
    #     MATCH returns: hit -> 0x10000 | action ; miss -> 0.
    # ============================================================
    li   a1, 0x0800
    li   a2, 0x0011
    MSET a3, a1, a2, 0          # install slot0; a3 <- slot index 0
    bnez a3, fail               # MSET returns the slot written (0)

    li   a1, 0x86DD
    li   a2, 0x0022
    MSET a3, a1, a2, 1          # slot1; a3 <- 1
    li   a4, 1
    bne  a3, a4, fail

    li   a1, 0x0806
    li   a2, 0x00FF
    MSET a3, a1, a2, 2          # slot2; a3 <- 2
    li   a4, 2
    bne  a3, a4, fail

    # HIT slot0: key 0x0800 -> 0x10000 | 0x0011 = 0x10011
    li   a1, 0x0800
    MATCH a3, a1, x0
    li   a4, 0x10011
    bne  a3, a4, fail

    # HIT slot1: key 0x86DD -> 0x10022
    li   a1, 0x86DD
    MATCH a3, a1, x0
    li   a4, 0x10022
    bne  a3, a4, fail

    # HIT slot2: key 0x0806 -> 0x100FF
    li   a1, 0x0806
    MATCH a3, a1, x0
    li   a4, 0x100FF
    bne  a3, a4, fail

    # MISS: key 0x1234 matches no rule -> 0 (hit flag clear)
    li   a1, 0x1234
    MATCH a3, a1, x0
    bnez a3, fail              # negative control: a miss MUST return 0

    # OVERWRITE slot0 with a new action, confirm the table is mutable.
    #   slot0: key 0x0800 -> action 0x0099
    li   a1, 0x0800
    li   a2, 0x0099
    MSET a3, a1, a2, 0
    li   a1, 0x0800
    MATCH a3, a1, x0
    li   a4, 0x10099          # now the updated action
    bne  a3, a4, fail

    # ============================================================
    # (G) SPECIALTY: LONGEST-PREFIX-MATCH ROUTE TABLE (2nd table stage)
    #     The parse->match->action pipeline's second stage: a routing table
    #     where the LONGEST matching prefix wins. Install overlapping routes
    #     and confirm specificity ordering, a default route, and a no-route.
    #
    #       slot0: 0.0.0.0/0        -> nexthop 0x00D0 (default gateway)
    #       slot1: 0x0A000000/8     (10.0.0.0/8)   -> nexthop 0x00A8
    #       slot2: 0x0A0B0000/16    (10.11.0.0/16) -> nexthop 0x00B0
    #       slot3: 0x0A0B0C00/24    (10.11.12.0/24)-> nexthop 0x00C0
    #
    #     nexthop lives in rs2[31:16], plen in rs2[5:0]. LPM returns
    #       hit -> 0x10000 | nexthop ; miss -> 0.
    # ============================================================
    # slot0: default route /0, nexthop 0x00D0  (plen=0, nh<<16 = 0x00D00000)
    li   a1, 0x00000000
    li   a2, 0x00D00000        # nexthop=0x00D0, plen=0
    LPMSET a3, a1, a2, 0
    bnez a3, fail              # LPMSET returns slot 0

    # slot1: 10.0.0.0/8, nexthop 0x00A8
    li   a1, 0x0A000000
    li   a2, 0x00A80008        # nexthop=0x00A8, plen=8
    LPMSET a3, a1, a2, 1
    li   a4, 1
    bne  a3, a4, fail

    # slot2: 10.11.0.0/16, nexthop 0x00B0
    li   a1, 0x0A0B0000
    li   a2, 0x00B00010        # nexthop=0x00B0, plen=16
    LPMSET a3, a1, a2, 2
    li   a4, 2
    bne  a3, a4, fail

    # slot3: 10.11.12.0/24, nexthop 0x00C0
    li   a1, 0x0A0B0C00
    li   a2, 0x00C00018        # nexthop=0x00C0, plen=24
    LPMSET a3, a1, a2, 3
    li   a4, 3
    bne  a3, a4, fail

    # LOOKUP 10.11.12.5 -> matches /0,/8,/16,/24; longest (/24) wins -> 0x00C0
    li   a1, 0x0A0B0C05
    LPM  a3, a1, x0
    li   a4, 0x100C0
    bne  a3, a4, fail

    # LOOKUP 10.11.99.7 -> matches /0,/8,/16; longest (/16) wins -> 0x00B0
    li   a1, 0x0A0B6307
    LPM  a3, a1, x0
    li   a4, 0x100B0
    bne  a3, a4, fail

    # LOOKUP 10.55.1.1 -> matches /0,/8; longest (/8) wins -> 0x00A8
    li   a1, 0x0A370101
    LPM  a3, a1, x0
    li   a4, 0x100A8
    bne  a3, a4, fail

    # LOOKUP 172.16.0.1 -> matches only /0 default -> 0x00D0
    li   a1, 0xAC100001
    LPM  a3, a1, x0
    li   a4, 0x100D0
    bne  a3, a4, fail

    # DEFAULT-MISS negative control: with NO default route, an unmatched key
    # must return 0. Overwrite slot0's /0 default with a specific /32 host route
    # that the probe key does NOT match, then confirm the probe misses.
    #   slot0: 0x0A0B0C07/32 -> nexthop 0x00E0 (host route, replaces default)
    li   a1, 0x0A0B0C07
    li   a2, 0x00E00020        # nexthop=0x00E0, plen=32
    LPMSET a3, a1, a2, 0
    # probe 200.200.200.200: matches none of /32(slot0),/8,/16,/24 -> MISS (0)
    li   a1, 0xC8C8C8C8
    LPM  a3, a1, x0
    bnez a3, fail             # negative control: no-route MUST return 0

    # and the /32 host route itself is an exact hit -> 0x00E0
    li   a1, 0x0A0B0C07
    LPM  a3, a1, x0
    li   a4, 0x100E0
    bne  a3, a4, fail

    # PARSE->MATCH->LPM PIPELINE: extract a dst-IP field from a packet word with
    # PEXT, feed it through the /8 route. Header word 0x0A375566 (net bytes
    # 0A 37 55 66); pull all 4 bytes host-endian = 0x0A375566, route it -> /8.
    li   s1, 0x0A375566
    li   a2, 0
    PEXT a1, s1, a2, 4        # a1 = 0x0A375566 (parsed dst IP)
    LPM  a3, a1, x0           # match+action: /8 route -> 0x00A8
    li   a4, 0x100A8
    bne  a3, a4, fail

    # all checks passed
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b

fail:
    li   t0, 0x20000000
    li   t1, 2
    sw   t1, 0(t0)
2:  j    2b
