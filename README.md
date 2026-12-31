<div align="center">

# 3-SIPP-EN

**A 3-stage RV32IMAC core with packet-processing instructions, for header parsing, checksums and table lookups**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Pipeline-3--stage%20in--order-purple" alt="Pipeline"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-3.74-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-1.72-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-105%20MHz-0969da" alt="Artix-7 clock"/>
  <a href="https://github.com/OR5-LABS/3-SIPP-EN/actions/workflows/ci.yml"><img src="https://github.com/OR5-LABS/3-SIPP-EN/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen" alt="or5.org"/></a>
</p>

</div>

![Block diagram of 3-SIPP-EN: three pipeline stages and result register, packet units](diagram.svg)

## Overview

3-SIPP-EN extracts header fields, adds Internet checksums and looks up flows and routes with single instructions inside its pipeline. It runs bare-metal data-plane code in one execution mode.

|  |  |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zifencei` and custom packet instructions |
| **Pipeline** | 3 stages in order (`F` → `X` → `W`), 128-entry two-way BTB, 256-entry gshare, 8-entry return stack |
| **Lookup tables** | Exact match on 16-bit keys and longest-prefix match on 32-bit addresses, four entries each |
| **Execution model** | Single execution mode. `ECALL`, `MRET`, `WFI`, CSR instructions and undefined codes retire without effect; `EBREAK` halts the core in `RISCV_DEBUG` builds |
| **Memory interface** | Separate instruction and data ports for synchronous memory: address in one cycle, data in the next |
| **Debug** | Run-control port (`RISCV_DEBUG`): halt, resume, GPR access, `EBREAK` entry |
| **Target FPGA** | Digilent Arty A7-100T |

## Features

- **Packet instructions run back to back,** also directly after the load of their operand
- **Header fields in either byte order:** `PEXT` reads a network-order word or a word as loaded by `LW`
- **Lookup in one instruction:** `MATCH` and `LPM` return the hit flag and the action or next hop
- **Branch prediction:** a correctly predicted branch, jump or return costs one cycle, a wrong prediction three
- **Misaligned loads and stores** complete in hardware as two memory accesses
- **Verification port:** RVFI trace (`RISCV_FORMAL`)
- **Plain SystemVerilog** without proprietary IP

## Performance

Measured on the Digilent Arty A7-100T, code and data in on-chip block RAM, GCC 14.2.0, unmodified EEMBC CoreMark sources.

| Benchmark | Default, per MHz | at 105 MHz | Compact, per MHz | at 105 MHz |
| :--- | :---: | :---: | :---: | :---: |
| CoreMark, `rv32im` | **3.735** | 392.2 | **3.735** | 392.2 |
| Dhrystone 2.1 | **1.725** | 181.1 DMIPS | **1.709** | 179.5 DMIPS |

Packet work, cycles in simulation, the same in both configurations:

| Task | RV32IM code | Packet instructions |
| :--- | :---: | :---: |
| Internet checksum, 1,500 bytes | 1,617 | 853 (1.9×) |
| Parse, classify and route 64 packets | 3,325 | 1,650 (2.0×) |

Benchmark design and commands: [fpga/arty_bench/](fpga/arty_bench/README.md).

## FPGA Implementation

The core in the benchmark SoC, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1`.

|  | Default | Compact |
| :--- | :---: | :---: |
| Clock (timing met) | 105 MHz | 105 MHz |
| LUTs | 3,153 | 2,644 |
| Registers | 1,486 | 1,276 |
| DSP blocks | 4 | 4 |
| Block RAM | 0 | 0 |

The compact configuration (`COMPACT=1`) has the same instructions: [docs/compact.md](docs/compact.md).

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (Sail reference) | **89 / 89** in both configurations |
| Random programs against an instruction-set model | 15,600,000 instructions, 0 differences |
| Bounded formal checks (`riscv-formal`) | **77 / 77** in both configurations |
| Upstream `riscv-tests` | 62 / 62 |
| CoreMark and Dhrystone on the board | validated in both configurations |

Full report: [tests.md](tests.md).

## Getting Started

### Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| Verilator | 5.020 or later | RTL simulation |
| RISC-V GCC | 13.2 or later, `riscv-none-elf-*` or `riscv64-unknown-elf-*` | Test programs and firmware |
| Python | 3.10 or later | Memory images |
| Vivado | 2023.2 | FPGA builds |

`RISCV_TC=/path/to/toolchain/bin` selects a toolchain that is not on `PATH`.

### Build and test

```bash
./build.sh            # smoke test: ALU, memory, packet instructions
./run_debug.sh        # debug port: halt, register access, resume, negative control
./run_directed.sh     # directed tests and halts at random moments
./run_rvfi.sh         # consistency of the RVFI trace, negative control
./run_tests.sh        # all of the above, compared with tests/expected.txt
tests/compact.sh      # all of the above on the compact configuration
```

## Custom Instructions

Opcode custom-0 (`0x0B`), R-type format.

| funct3 | Instruction | Operation |
| :--- | :--- | :--- |
| 0 | `PEXT` | rd = field of funct7[1:0] + 1 bytes of rs1, starting at byte rs2[1:0], zero-extended |
| 1 | `CKSUM` | rd = 16-bit ones'-complement sum of the four halfwords of rs1 and rs2 |
| 2 | `MSET` | Match entry funct7[1:0] = key rs1[15:0], action rs2[15:0]; rd = entry number |
| 3 | `MATCH` | rd = {1, action} of the lowest matching entry, or 0 |
| 4 | `LPMSET` | Route entry funct7[1:0] = prefix rs1, length rs2[5:0], next hop rs2[31:16]; rd = entry number |
| 5 | `LPM` | rd = {1, next hop} of the longest matching prefix, or 0 |

Byte order, corner cases and timing: [docs/design-notes.md](docs/design-notes.md#packet-instructions).

## Repository Layout

```
3-SIPP-EN/
├── rtl/
│   ├── three_sipp_fetch.sv     fetch, branch prediction, compressed-instruction alignment
│   ├── three_sipp_div.sv       iterative divider
│   ├── three_sipp_alu.sv       RV32I ALU
│   ├── three_sipp_en_core.sv   pipeline, custom instructions
│   └── three_sipp_en_soc.sv    minimal SoC wrapper (IMEM, DRAM, tohost)
├── shared/
│   └── three_sipp_esr/rtl/     older 3-SIPP-ESR files; this core uses the package,
│                               register file, compressed-instruction expander and
│                               immediate generator
├── tb/                         testbenches (tb_three_sipp_en, debug, ebreak, halt, rvfi)
├── programs/                   smoke and debug test programs (assembly)
├── tests/                      verdict checking helpers & expected.txt baseline
├── sw/directed/                directed test programs
├── verif/                      architecture tests, random tests, result files
├── fpga/arty_bench/            benchmark design for the Arty A7-100T
└── docs/                       design notes, compact configuration
```

## Documentation

- [tests.md](tests.md): all tests and results
- [docs/design-notes.md](docs/design-notes.md): microarchitecture and instruction timing
- [docs/compact.md](docs/compact.md): compact configuration and its parameters
- [verif/README.md](verif/README.md): set-up of the reference tests
- [fpga/arty_bench/README.md](fpga/arty_bench/README.md): benchmark design for the Arty A7-100T

## License

Released under the [MIT License](LICENSE).
