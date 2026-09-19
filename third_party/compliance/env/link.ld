/* Setu compliance link script.
 *
 * The official riscv-tests expect ONE unified read/write memory holding text,
 * rodata and data together. The Setu SoC (rtl/setu_soc.sv) has a 32 KiB
 * instruction memory at 0x0 and a 32 KiB data memory whose base is the
 * DRAM_BASE parameter; tb/tb_setu_isa.sv instantiates it with DRAM_BASE = 0 and
 * loads the same image into both arrays, so the two overlay one 32 KiB unified
 * memory at 0x0. setu_core resets its PC to 0x0, which is therefore the entry
 * point. The result register (tohost) lives outside that window at 0x2000_0000.
 */
OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS {
  . = 0x00000000;
  .text.init : { *(.text.init) }
  .text      : { *(.text) *(.text.*) }
  .rodata    : { *(.rodata) *(.rodata.*) *(.srodata*) }
  . = ALIGN(8);
  .data      : { *(.data) *(.data.*) *(.sdata*) *(.sdata.*) }
  .bss       : { *(.bss) *(.bss.*) *(.sbss*) *(COMMON) }
  . = ALIGN(8);
  _end = .;
}
