# Benchmark Reports

Detailed results from running CoreMark and Dhrystone 2.1 on the 3-SIPP-EN SmartNIC processor core. Measurements are taken in Verilator simulation.

---

## Architecture Note: Cycle Measurement in 3-SIPP-EN

3-SIPP-EN is engineered as a lean, dedicated data-plane packet processor without an architectural CSR file or CLINT timer. To enable cycle-accurate benchmarking in Verilator simulation, the testbench (`tb/tb_three_sipp_en.sv`) mirrors the running simulation clock cycle count to the top of DRAM (`0x8000_7FFC`). The port-layer functions in `core_portme.c` and `dhry_port.c` read this address to capture true start and end cycles without any modifications to the RTL or datapath.

---

## Reproducing the Results

Build the Verilator simulator first (only needed once):

```bash
make          # or: ./build.sh
```

Then run the benchmarks:

```bash
cd coremark  && ./run_coremark.sh
cd dhrystone && ./run_dhrystone.sh
```

Or run all benchmarks via Makefile:

```bash
make bench
```

---

## CoreMark

CoreMark is an industry-standard benchmark designed to stress integer computation — it exercises list processing, matrix operations, and finite-state machine transitions without touching floating point.

The port uses the bare-metal `barebones` configuration, compiled at `-O2` with the RISC-V GCC toolchain.

| Metric | Simulation (100 MHz eq.) |
| :--- | :---: |
| Iterations run | 10 |
| Cycles per iteration | 372,663 |
| Total cycles (10 iterations) | 3,726,639 |
| Iterations / sec (at 100 MHz) | 268 |
| **CoreMark / MHz** | **2.68** |
| Validation | **Correct operation validated** |
| Verdict | **PASS** (`tohost = 1`) |

### Compiler flags

```text
-O2 -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -fno-pic -Wl,--no-relax -fno-builtin
```

---

## Dhrystone 2.1

Dhrystone is a synthetic workload that focuses on integer and string operations and has historically been used as a proxy for general-purpose CPU performance.

The port runs 1,000 iterations to verify compiler and execution correctness.

| Metric | Simulation (100 MHz eq.) |
| :--- | :---: |
| Iterations run | 1,000 |
| Cycles per iteration | 555 |
| Dhrystones / sec (at 50 MHz) | 90,087 |
| DMIPS (at 50 MHz) | 51.27 |
| **DMIPS / MHz** | **1.025** |
| Validation | **Execution ends, all global variable checks PASS** |
| Verdict | **PASS** (`tohost = 1`) |

### Compiler flags

```text
-O2 -march=rv32im -mabi=ilp32 -nostdlib -fno-pic -Wl,--no-relax
```

---

## Notes

- Results are from Verilator simulation, which is cycle-accurate.
- All code/data accesses target single-cycle synchronous memory in the SoC model.
- Dedicated hardware multiplier/divider, RVC expander, and in-pipeline packet-processing engine (`PEXT`, `CKSUM`) are active.
