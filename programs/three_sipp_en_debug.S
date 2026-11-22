# ============================================================================
# three_sipp_en_debug.S — tiny program for the RISC-V Debug-Module testbench.
#
# The debug TB (tb_three_sipp_en_debug.sv) drives three_sipp_en_core's direct DM port. This
# program gives it something to halt into, inspect, patch, and resume:
#
#   * x5 is loaded with a known "computed" value 0xAAAA0001 (built from parts,
#     so it is unmistakably the program's own result, not a power-up default).
#   * x6 holds the DRAM store address 0x80000100.
#   * The main loop stores x5 -> [x6] on every iteration and increments x7.
#
# The TB:
#   1. lets the program run so x5 = 0xAAAA0001 and the loop is spinning,
#   2. asserts haltreq -> core parks (dpc inside the loop),
#   3. abstract-READs x5 and checks it == 0xAAAA0001,
#   4. abstract-WRITES x5 <- 0x5555BEEF,
#   5. resumes; the loop then stores the DEBUG-WRITTEN 0x5555BEEF to [x6],
#   6. TB reads DRAM[0x80000100] and confirms it is 0x5555BEEF.
#
# There is no tohost/exit: the program spins forever; the TB drives the whole
# flow and calls $finish itself.
# ============================================================================
    .section .text.init, "ax"
    .globl _start
_start:
    # build x5 = 0xAAAA0001 from immediates (recognizable, program-computed)
    lui   x5, 0xAAAA0          # x5 = 0xAAAA0000
    addi  x5, x5, 1            # x5 = 0xAAAA0001

    li    x6, 0x80000100       # DRAM store address
    li    x7, 0                # iteration counter

loop:
    sw    x5, 0(x6)            # store the (possibly debug-patched) x5 to DRAM
    addi  x7, x7, 1            # bump counter so progress is observable
    jal   x0, loop            # spin forever
