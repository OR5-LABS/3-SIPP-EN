# Compact configuration

`three_sipp_en_core #(.COMPACT(1))` is a smaller version of the core with the same instructions,
custom instructions and interfaces. The default, `COMPACT=0`, is the full-speed core.

Synthesis and quick builds at commit `a402aa7`:

| | Default | Compact |
|---|---|---|
| Core LUTs, quick place and route | 3,131 | **2,584** (-17%) |
| Core flip-flops, quick place and route | 1,480 | 1,254 |
| Fmax, quick place and route, Arty A7-100T (-1) | 105.3 MHz | 104.7 MHz |
| Dhrystone, simulation | 1.724 DMIPS/MHz | 1.709 DMIPS/MHz |
| CoreMark, simulation | 3.734 CoreMark/MHz | 3.734 CoreMark/MHz |
| Packet benchmark, simulation (checksum / 64 packets) | 853 / 1,650 cycles | 853 / 1,650 cycles |
| Divide, quotient bits per cycle | 2, first bit aligned | 1, only leading zeros of the dividend skipped |

## On the board

Arty A7-100T (-1), full-effort build of commit `1018c9a`, timing met at 105 MHz (WNS +0.405 ns). Logs: [fpga/arty_bench/results/compact](../fpga/arty_bench/results/compact).

| 105 MHz | Default | Compact |
|---|---|---|
| Core LUTs / registers / DSP | 3,153 / 1,486 / 4 | **2,644** / 1,276 / 4 |
| CoreMark/MHz, `rv32im` | 3.735 | 3.735 (392.2 CoreMark) |
| DMIPS/MHz | 1.725 | 1.709 (179.5 DMIPS) |

## What changes

`COMPACT=1` sets these parameters; each can also be set alone.

| Parameter | Default | Compact | Effect |
|---|---|---|---|
| `BTB_VRAM` | 0 | 1 | Valid and replacement bits of the BTB in LUTRAM instead of flip-flops. Reset does not clear them; they are empty after configuration. |
| `BTB_TAG` | 0 (all bits) | 10 | Partial tags. Code 128 KB apart can hit the wrong entry. |
| `BTB_TGT` | 0 (all bits) | 16 | Target bits stored; the rest come from the PC. A jump to another 128 KB block is mispredicted. |
| `DIV_ALIGN`, `DIV_STEP2` | 1, 1 | 0, 0 | Smaller, slower divider. |
| `AMO_SHARE` | 0 | 1 | One comparator for `AMOMIN[U]`/`AMOMAX[U]`. |

The predictor options only affect speed: every prediction is checked in execute, also on
instructions that are not jumps, so a false hit costs two cycles and nothing else. The benchmark
programs fit in 64 KB, so they do not show the cost of partial tags in larger programs.
An ASIC version of `BTB_VRAM=1` would need the memory initialised; the FPGA does this itself.

## Measured points

Synthesis only (Vivado 2023.2, `arty_top` at 100 MHz, LUTs of the core), scores from simulation
(Dhrystone 20,000 runs, CoreMark 10 iterations). "-" means not simulated.

| Setting | LUTs | Divider | Fetch | DMIPS/MHz | CoreMark/MHz |
|---|---|---|---|---|---|
| Default | 3,101 | 430 | 1,649 | 1.724 | 3.734 |
| `BTB_VRAM=1` | 2,880 | 430 | 1,415 | - | - |
| `BTB_TAG=8` | 3,038 | 430 | 1,586 | 1.724 | 3.683 |
| `BTB_TAG=10` | - | - | - | 1.724 | 3.734 |
| `BTB_TAG=12` | - | - | - | 1.724 | 3.734 |
| `BTB_TGT=16` | 3,077 | 430 | 1,611 | 1.724 | 3.734 |
| `BTB_BITS=6` (half the BTB) | 2,913 | 430 | 1,448 | 1.724 | 3.725 |
| `DIV_ALIGN=0` | 2,994 | 336 | 1,636 | 1.719 | 3.734 |
| `DIV_STEP2=0` | 3,016 | 345 | 1,649 | 1.719 | 3.734 |
| `DIV_ALIGN=0, DIV_STEP2=0` | 2,914 | 256 | 1,636 | 1.709 | 3.734 |
| `AMO_SHARE=1` | 3,054 | 431 | 1,646 | - | - |
| V + tag 8 + AMO | 2,772 | 431 | 1,351 | - | - |
| V + tag 8 + target 16 + AMO | 2,719 | 431 | 1,298 | 1.724 | 3.683 |
| the same + `DIV_STEP2=0` | 2,634 | 346 | 1,298 | 1.719 | 3.683 |
| the same + `DIV_ALIGN=0` | 2,611 | 336 | 1,285 | 1.719 | 3.683 |
| the same + both divider options | 2,531 | 256 | 1,285 | 1.709 | 3.683 |
| the same + `DIV_STEP2=0`, `BTB_BITS=6` | 2,597 | 346 | 1,261 | 1.719 | 3.698 |
| **`COMPACT=1`** | **2,539** | 256 | 1,293 | 1.709 | 3.734 |
| `COMPACT=1, BTB_BITS=6` | 2,504 | 256 | 1,258 | 1.709 | 3.725 |
| compact, `BTB_BITS=5` | - | - | - | 1.542 | 3.694 |

V is `BTB_VRAM=1`. LUT counts of `u_fetch` include logic that synthesis moved in from execute.

## Checks

Default (`COMPACT=0`), at commit `a402aa7`: the synthesised netlist has the same registers, memories and ports as commit
`56f707d`, each fed by the same logic (1,821 end points compared, 0 different; only generated wire
names differ). 400,000 random instructions in lockstep and all repository tests pass.

Compact (`COMPACT=1`), in simulation, at commit `1018c9a`:

- 7,200,000 random instructions in lockstep with an instruction-set model, 1,200,000 of them with
  debug halts
- at commit `a402aa7` also 1.2 million with 2-bit tags and 6-bit targets, which makes false BTB hits frequent
- riscv-tests 62 of 62; certification tests (`verif/`) 89 of 89; all repository tests; packet benchmark

## Use

```bash
tests/compact.sh                                       # repository tests on the compact core
fpga/arty_bench/bench.sh -c -f 100                     # build and run on the Arty
VARGS=-GCOMPACT=1 fpga/arty_bench/sim.sh firmware.mem  # benchmark in simulation
```
