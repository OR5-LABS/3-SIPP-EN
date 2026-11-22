// ============================================================================
// tb_three_sipp_en_isa.sv — harness for the OFFICIAL riscv-tests ISA suite on 3-SIPP-EN.
//   vvp sim/tb_three_sipp_en_isa +IMEM=build/isa/rv32ui-add.hex
//
// It runs the unmodified three_sipp_en_soc / three_sipp_en_core. The only configuration change is
// DRAM_BASE = 0: the SoC's instruction memory (32 KiB at 0x0, fetch only) and
// its data memory (32 KiB at DRAM_BASE) are then overlaid on the same address
// window, and loading the same image into both arrays gives the single unified
// read/write memory the riscv-tests sources expect. three_sipp_en_core resets its PC to
// 0x0, so the image's entry point is its first word. The tohost result register
// stays at 0x2000_0000, outside the 32 KiB window.
//
// Verdict (third_party/compliance/env/riscv_test.h writes these):
//   tohost == 1            -> "[ISA] PASS"
//   tohost == (n<<1)|1     -> "[ISA] FAIL" for riscv-tests test number n
//   no tohost write in time-> "[ISA] TIMEOUT"
// ============================================================================
`timescale 1ns/1ps

module tb_three_sipp_en_isa;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  localparam int unsigned MEM_WORDS = 8192;   // 32 KiB, matches three_sipp_en_soc

  three_sipp_en_soc #(.DRAM_BASE(32'h0000_0000)) dut (
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string  imem_file; integer i;
  integer max_cycles = 200000;

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin
      $display("[ISA] FATAL: no +IMEM"); $finish;
    end
    void'($value$plusargs("MAXCYCLES=%d", max_cycles));
    // zero both arrays, then load the one image into both: imem is what the
    // core fetches, dram is what it loads from and stores to.
    for (i = 0; i < MEM_WORDS; i = i + 1) begin
      dut.imem[i] = 32'h0; dut.dram[i] = 32'h0;
    end
    $readmemh(imem_file, dut.imem);
    $readmemh(imem_file, dut.dram);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      if (tohost == 32'd1)
        $display("[ISA] PASS (tohost=0x%08x, %0d cycles)", tohost, cycle);
      else if (tohost[0])
        $display("[ISA] FAIL riscv-tests test %0d (tohost=0x%08x, %0d cycles)",
                 tohost >> 1, tohost, cycle);
      else
        $display("[ISA] FAIL unexpected tohost=0x%08x (%0d cycles)", tohost, cycle);
      $finish;
    end
    if (cycle > max_cycles) begin
      $display("[ISA] TIMEOUT after %0d cycles with no tohost write", cycle);
      $finish;
    end
  end
endmodule
