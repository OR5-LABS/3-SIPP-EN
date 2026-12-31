# Test report: 3-SIPP-EN

## 1. Summary

- **Tested RTL:** commit `1018c9a`; the RTL of the published version is identical in every line of code
- **Configurations:** default, and compact (`COMPACT=1`)
- **Tools:** Verilator 5.036, GCC 14.2.0, Sail RISC-V model 0.17.1, Yosys 0.72+120, Vivado 2023.2

| Test | What it checks | Amount | Result | Section |
| :--- | :--- | :--- | :--- | :--- |
| Repository regression | basic functions, by self-checking programs | 4 scripts × 2 configurations | all pass | [2](#2-repository-regression) |
| Architecture tests | ISA behaviour against the Sail model | 89 programs × 2 | 89 / 89 | [4](#4-risc-v-architecture-tests) |
| Random programs against an instruction-set model | every register and store result | 15,600,000 instructions | 0 differences | [5](#5-random-programs-against-an-instruction-set-model) |
| Upstream `riscv-tests` | single instructions | 62 programs × 2 | 62 / 62 | [6](#6-upstream-riscv-tests) |
| `riscv-formal` | instruction results, PC, registers, progress | 77 checks × 2, and 4 at depth 13 | all pass | [7](#7-formal-checks) |
| Proofs of compact units | equality with a reference | 1 unit | proven | [7](#7-formal-checks) |
| Debug halts during random programs | no instruction lost or repeated | 91,593 halts | 0 failures | [8](#8-special-tests) |
| Divider unit against C arithmetic | quotients and remainders of the compact divider | 4,000,676 divides | 0 wrong | [8](#8-special-tests) |
| Packet benchmark | packet instructions against RV32IM code | 2 tasks × 2 | equal results | [8](#8-special-tests) |
| All instruction codes | decoding | 2³⁰ + 49,152 codes | as specified | [9](#9-check-of-all-instruction-codes) |
| CoreMark and Dhrystone | the core on the FPGA | 4 runs | all validated | [11](#11-board) |
| Place and route | timing of the full design | 2 builds | timing met | [12](#12-fpga-implementation) |

## 2. Repository regression

`./run_tests.sh` runs every script and compares its exit code and its number of PASS and FAIL lines with [tests/expected.txt](tests/expected.txt). `tests/compact.sh` does the same with `COMPACT=1`.

| Script | What it checks | PASS lines | FAIL lines of negative controls | Default | Compact |
| :--- | :--- | :---: | :---: | :---: | :---: |
| `build.sh` | Smoke program: ALU, multiply, divide, branches, memory, `PEXT`, `CKSUM`, both tables | 1 | 0 | pass | pass |
| `run_debug.sh` | Debug port: halt, read and write a register, resume; negative control | 2 | 0 | pass | pass |
| `run_rvfi.sh` | RVFI trace of the smoke program: order, next PC, instruction word, `x0`, store data; negative control | 2 | 2 | pass | pass |
| `run_directed.sh` | 5 directed programs, the `EBREAK` test and the halt test | 7 | 0 | pass | pass |

## 3. Directed tests

Programs in [sw/directed/](sw/directed/), started by `run_directed.sh`. Each program checks itself and stores its verdict.

| Program | What it covers | Result |
| :--- | :--- | :--- |
| `cksum_carry` | `CKSUM` keeps the carry out of bit 31 | pass |
| `tables` | `MATCH` and `LPM` against a software model: 300 random table updates, each followed at once by both lookups, with overlapping entries and equal prefix lengths | pass |
| `undef_nop` | Undefined 32-bit codes change neither registers nor memory | pass |
| `undef_rvc` | The eleven codes of Zcb and four reserved 16-bit codes have no effect; the next instruction runs | pass |
| `undef_system` | `ECALL`, `EBREAK`, `MRET`, `WFI`, their forms with register fields, and CSR instructions have no effect | pass |
| `undef_ebreak` | Debug build: `EBREAK` halts the core, the same code with a register field does not (testbench `tb_three_sipp_en_ebreak`) | pass |
| `halt_stress` | 200 loop iterations with atomics and multiplies while the core is halted and resumed at random | pass |

## 4. RISC-V architecture tests

Suite: `riscv-arch-test`, commit `ff048d2`. Reference: Sail RISC-V model 0.17.1. Compiler: GCC 15.2.0. Simulator: Verilator 5.036. The tests are chosen from the description of the core in [verif/act/mkconfig.py](verif/act/mkconfig.py) and check themselves.

| Group | Subject | Default | Compact |
| :--- | :--- | :--- | :--- |
| `rv32i/I` | base instructions | 39 / 39 | 39 / 39 |
| `rv32i/M` | multiply and divide | 8 / 8 | 8 / 8 |
| `rv32i/Zaamo` | atomic operations | 9 / 9 | 9 / 9 |
| `rv32i/Zalrsc` | `LR.W`, `SC.W` | 2 / 2 | 2 / 2 |
| `rv32i/Zca` | 16-bit instructions | 26 / 26 | 26 / 26 |
| `rv32i/Zifencei` | `FENCE.I` | 1 / 1 | 1 / 1 |
| `rv32i/Zmmul` | multiply | 4 / 4 | 4 / 4 |
| **Total** |  | **89 / 89** | **89 / 89** |

## 5. Random programs against an instruction-set model

Each program runs on the RTL and on an independently written instruction-set model at the same time. The bench compares the address and the destination register of every instruction and every stored word.

The generator makes straight code, forward branches, loops, calls and returns, indirect jumps, self-modified code with `FENCE.I`, misaligned accesses, atomics, 16-bit instructions, all packet instructions, and undefined codes: `SYSTEM` forms with register fields, codes of Zcb and reserved 16-bit codes.

| Run | Configuration | Seeds | Instructions | Clock cycles | Halts | Differences |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: |
| Random programs | default | 1000000–1000399 | 6,000,000 | 8,633,749 |  | 0 |
| With debug halts | default | 1100000–1100079 | 1,200,000 | 2,319,969 | 43,520 | 0 |
| Random programs | compact | 1000000–1000399 | 6,000,000 | 9,916,151 |  | 0 |
| With debug halts | compact | 1100000–1100079 | 1,200,000 | 2,636,556 | 48,073 | 0 |
| 2-bit tags in the target buffer | compact | 1200000–1200079 | 1,200,000 | 2,525,840 |  | 0 |
| **Total** |  |  | **15,600,000** |  | **91,593** | **0** |

The 2-bit tags make false predictor hits frequent.

## 6. Upstream riscv-tests

`riscv-tests`, commit `d11abcf`, GCC 14.2.0. Both configurations give the same result.

| Group | Subject | Result |
| :--- | :--- | :--- |
| `rv32ui` | base instructions, `FENCE.I`, misaligned accesses | 43 / 43 |
| `rv32um` | multiply and divide | 8 / 8 |
| `rv32ua` | atomics | 10 / 10 |
| `rv32uc` | 16-bit instructions | 1 / 1 |
| **Total** |  | **62 / 62** |

The test environment reports through the `tohost` address.

## 7. Formal checks

`riscv-formal`, commit `c992aa6`, Yosys 0.72+120, solver boolector. The checks are bounded: no counterexample exists within the stated depth from reset, for any program and any memory contents. Multiply and divide use the alternative operations of `riscv-formal`.

| Group | Checks | Property | Depth, cycles | Default | Compact |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Consistency | 6 | `causal`: a register is read after it was written; `cover`: the harness reaches retirements; `pc_bwd`: the PC agrees with the previous instruction; `pc_fwd`: the PC agrees with the next instruction; `reg`: a register reads the last written value; `unique`: no instruction retires twice | 10 | pass | pass |
| RV32I instructions | 37 | `add`, `addi`, `and`, `andi`, `auipc`, `beq`, `bge`, `bgeu`, `blt`, `bltu`, `bne`, `jal`, `jalr`, `lb`, `lbu`, `lh`, `lhu`, `lui`, `lw`, `or`, `ori`, `sb`, `sh`, `sll`, `slli`, `slt`, `slti`, `sltiu`, `sltu`, `sra`, `srai`, `srl`, `srli`, `sub`, `sw`, `xor`, `xori` | 10 | pass | pass |
| RV32M instructions | 8 | `div`, `divu`, `mul`, `mulh`, `mulhsu`, `mulhu`, `rem`, `remu` | 10; compact divides also 13 | pass | pass |
| 16-bit instructions | 25 | `c_add`, `c_addi`, `c_addi16sp`, `c_addi4spn`, `c_and`, `c_andi`, `c_beqz`, `c_bnez`, `c_j`, `c_jal`, `c_jalr`, `c_jr`, `c_li`, `c_lui`, `c_lw`, `c_lwsp`, `c_mv`, `c_or`, `c_slli`, `c_srai`, `c_srli`, `c_sub`, `c_sw`, `c_swsp`, `c_xor` | 10 | pass | pass |
| `liveness` | 1 | every instruction retires | 24 | pass | pass |

Total: 77 of 77 in each configuration, and 4 of 4 divide checks at depth 13 in the compact one.

Units of the compact configuration, proven for any number of cycles by k-induction:

| Unit | Property | Result |
| :--- | :--- | :--- |
| Shared atomic comparator | the result of every atomic operation equals the reference | proven |

## 8. Special tests

**Debug halts.** Part of the random programs of section 5 ran with halt and resume at random moments: 43,520 halts in the default and 48,073 in the compact configuration, 0 differences.

**Packet benchmark.** The same C file with and without the packet instructions, on the benchmark SoC. The headers are Ethernet, IPv4 and UDP; one packet in eight is of another type. Both versions give the same results, in both configurations.

| Task | RV32IM code, cycles | Packet instructions, cycles | Speed-up |
| :--- | ---: | ---: | ---: |
| Internet checksum of 1,500 bytes | 1,617 | 853 | 1.9× |
| Parse, classify and route 64 packets | 3,325 | 1,650 | 2.0× |

**Divider.** 4,000,676 divides of the compact divider unit compared with C arithmetic in simulation: 0 wrong.

**Default configuration and the compact option.** The synthesised netlist of the default configuration at `a402aa7`, which added `COMPACT`, was compared with the netlist before it (`56f707d`): 1,821 end points, 0 different.

## 9. Check of all instruction codes

Every 32-bit code (2³⁰) and every 16-bit code (49,152) goes through the decode logic of the core. The result is compared with a table made from `riscv-opcodes`, which was itself compared with Spike.

| Codes | Result |
| :--- | :--- |
| Defined codes that the decoder rejects | 0 |
| Undefined codes outside the `SYSTEM` opcode | all rejected; they have no effect |
| `SYSTEM` opcode | retires without effect, as specified; 7,864,316 of its codes are undefined |

## 10. Test bench quality

Planted bugs, one at a time in a copy of the RTL, and negative controls. A test counts only if it reports them.

| Planted bug or control | Found by |
| :--- | :--- |
| 16-bit codes of Zcb execute | random programs (seed 1, instruction 112); `undef_rvc` |
| `EBREAK` with a register field halts the core | random programs (seed 1, instruction 1,184); `undef_ebreak` |
| `SC.W` always reports success (RTL `9912394`) | architecture tests (88 of 89) |
| Wrong selection for the atomic maximum, compact | formal proof of the unit |
| Debug register write skipped | `run_debug.sh` |
| Wrong expected trace order | `run_rvfi.sh` |

## 11. Board

Digilent Arty A7-100T, both configurations. The program is part of the bitstream; the board prints its own report on the UART. The cycle counter of the SoC gives the time.

| Configuration | Benchmark | Clock | Run | Cycles | Time | Per MHz | Score | Check |
| :--- | :--- | :---: | ---: | ---: | ---: | :---: | ---: | :--- |
| Default | CoreMark, `rv32im` | 105 MHz | 5,250 iterations | 1,405,494,200 | 13.4 s | 3.735 | 392.2 CoreMark | CRCs right |
| Default | Dhrystone 2.1 | 105 MHz | 1,000,000 runs | 330,000,087 | 3.1 s | 1.725 | 181.1 DMIPS | final values right |
| Compact | CoreMark, `rv32im` | 105 MHz | 5,250 iterations | 1,405,494,200 | 13.4 s | 3.735 | 392.2 CoreMark | CRCs right |
| Compact | Dhrystone 2.1 | 105 MHz | 1,000,000 runs | 333,000,087 | 3.2 s | 1.709 | 179.5 DMIPS | final values right |

CoreMark prints "Correct operation validated" after comparing the CRCs of its list, matrix and state parts (`0xe714`, `0x1fd7`, `0x8e3a`). Dhrystone compares its final variables. The CoreMark sources are the unmodified EEMBC files, checked by MD5.

Compiler: GCC 14.2.0, `-mabi=ilp32`.

- CoreMark: `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`
- Dhrystone: `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`, `rv32im`

The same programs in simulation, 40 iterations and 20,000 runs: 3.734 CoreMark/MHz and 1.724 DMIPS/MHz (default), 3.734 and 1.709 (compact).

## 12. FPGA implementation

AMD Vivado 2023.2, `xc7a100tcsg324-1`, full build of the benchmark design at RTL commit `1018c9a`. All timing constraints are met.

| Configuration | Part | LUTs | of these logic | of these memory | Registers | DSP blocks | Block RAM (36 Kb) | Clock | Slack, setup / hold |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Default | core | 3,153 | 2,915 | 238 | 1,486 | 4 | 0 | 105 MHz | +0.407 / +0.024 ns |
| Default | core and benchmark SoC | 3,213 | 2,975 | 238 | 1,621 | 4 | 24 |  |  |
| Compact | core | 2,644 | 2,485 | 159 | 1,276 | 4 | 0 | 105 MHz | +0.405 / +0.066 ns |
| Compact | core and benchmark SoC | 2,704 | 2,545 | 159 | 1,411 | 4 | 24 |  |  |

## 13. Tool versions

| Round | Verilator | GCC | Scope | Result |
| :--- | :--- | :--- | :--- | :--- |
| Main | 5.036 | 14.2.0 (architecture tests: 15.2.0) | all other tests of this report | as listed |
| Versions of the GitHub workflow | 5.020 | 13.2 | repository regression, default configuration, commit `8e7eb8a` | 4 / 4 scripts |

## 14. Errors found and fixed

| Error | Found or shown by | Fixed in |
| :--- | :--- | :--- |
| `C.LUI` to `x0`, a hint, was treated as undefined | architecture tests (version 2.7.4) | `3cb3eb7` |
| `CKSUM` lost the carry out of bit 31; undefined codes had an effect; instructions lost at a halt | random programs; directed tests added | `7df2904` |
| Eight of the eleven 16-bit codes of Zcb executed | random programs, `undef_rvc` | `1018c9a` |
| `EBREAK` with a register field halted debug builds | random programs, `undef_ebreak` | `1018c9a` |

## 15. Reproducing the results

```bash
./run_tests.sh                                  # repository regression
tests/compact.sh                                # the same on the compact configuration
fpga/arty_bench/bench.sh -f 105                 # CoreMark: build, program, run (Vivado, board)
fpga/arty_bench/bench.sh -f 105 -c              # the same for the compact configuration
fpga/arty_bench/bench.sh -b dhrystone -f 105    # Dhrystone
```

Architecture tests: [verif/README.md](verif/README.md). `riscv-tests` and `riscv-formal` come from their own repositories at the commits named above; the `riscv-formal` harness is in the 5-SIPP-ESR repository, `verif/formal`.

The packet benchmark: `fpga/arty_bench/sw/build.sh accel -o accel.mem`, then `fpga/arty_bench/sim.sh accel.mem`.
