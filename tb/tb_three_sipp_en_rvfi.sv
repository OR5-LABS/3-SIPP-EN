// ============================================================================
// tb_three_sipp_en_rvfi.sv — self-checking RVFI testbench for the DISTINCT 3-stage 3-SIPP-EN
// packet-plane core.
//   vvp sim/tb_three_sipp_en_rvfi +IMEM=programs/build/three_sipp_en_smoke.hex
//
// 3-SIPP-EN retires ≤1 instruction/cycle (in-order W stage), so its single RVFI
// channel is exact. This TB runs the real three_sipp_en_smoke program (RV32IM + the
// PEXT/CKSUM/MATCH packet ops + load/store round-trips) and asserts the core
// riscv-formal invariants on the W-stage RVFI port for every retirement:
//
//   (a) rvfi_order increments by exactly 1 on each rvfi_valid.
//   (b) rvfi_rd_addr == 0  ⇒  rvfi_rd_wdata == 0   (x0 sink).
//   (c) PC continuity: pc_wdata[n] == pc_rdata[n+1]  (no traps in this program).
//   (d) rvfi_insn matches the instruction actually stored at rvfi_pc_rdata.
//   (e) On a store (wmask != 0) the committed IMEM/DRAM word, masked, equals
//       rvfi_mem_wdata masked — i.e. the reported write is the real write.
//   (f) rvfi_insn is never X.
//
// tohost store 1 -> program PASS; all invariants + tohost==1 -> "RVFI: PASS".
// ============================================================================
`timescale 1ns/1ps

module tb_three_sipp_en_rvfi;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic        rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  three_sipp_en_soc dut (
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string  imem_file; integer i, errors = 0, checked = 0, stores = 0;
  // Negative control: +NEG=1 deliberately corrupts the order expectation on one
  // retire so checker (a) MUST fire -> proves the checker is load-bearing.
  integer neg = 0;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL no +IMEM"); $finish; end
    if ($value$plusargs("NEG=%d", neg)) $display("[RVFI] NEG mode = %0d", neg);
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 32'h0; end
    $display("[RVFI] Loading IMEM from: %s", imem_file);
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  // memory-image helper: word at a byte address (IMEM @0, DRAM @0x8000_0000).
  function automatic [31:0] mem_word(input [31:0] byte_addr);
    logic [31:0] a; a = {byte_addr[31:2], 2'b00};
    if (a >= 32'h8000_0000 && a < 32'h8000_0000 + 8192*4)
      mem_word = dut.dram[a[14:2] - 13'(32'h8000_0000 >> 2)];
    else if (a < 8192*4)
      mem_word = dut.imem[a[14:2]];
    else
      mem_word = 32'hx;
  endfunction

  logic [63:0] expect_order = 64'd0;
  logic [31:0] prev_pc_wdata; logic have_prev = 1'b0;
  logic        st_chk = 1'b0;              // store to examine in this cycle
  logic [31:0] st_addr, st_data; logic [3:0] st_mask; logic [63:0] st_order;

  // apply a byte mask to a word (for the store-commit check)
  function automatic [31:0] apply_mask(input [31:0] w, input [3:0] m);
    apply_mask = { m[3] ? w[31:24] : 8'h00, m[2] ? w[23:16] : 8'h00,
                   m[1] ? w[15:8]  : 8'h00, m[0] ? w[7:0]   : 8'h00 };
  endfunction

  always @(posedge clk) begin
    if (!rst && dut.u_core.rvfi_valid) begin
      checked = checked + 1;

      // (a) order contiguous.  In neg mode, skip one order tick at checked==8
      // so the reported order runs ahead of the expectation -> checker (a) fires.
      if (neg != 0 && checked == 8) expect_order = expect_order + 64'd1; // neg-ctrl inject
      if (dut.u_core.rvfi_order !== expect_order) begin
        $display("[RVFI] FAIL(a): order=%0d exp=%0d", dut.u_core.rvfi_order, expect_order);
        errors = errors + 1;
      end
      expect_order = dut.u_core.rvfi_order + 64'd1;

      // (b) x0 sink
      if (dut.u_core.rvfi_rd_addr == 5'd0 && dut.u_core.rvfi_rd_wdata != 32'd0) begin
        $display("[RVFI] FAIL(b): x0 wdata!=0 at order %0d", dut.u_core.rvfi_order);
        errors = errors + 1;
      end

      // (c) pc continuity (no traps in this program)
      if (have_prev && (dut.u_core.rvfi_pc_rdata !== prev_pc_wdata)) begin
        $display("[RVFI] FAIL(c): pc_rdata=%08x != prev pc_wdata=%08x (order %0d)",
                 dut.u_core.rvfi_pc_rdata, prev_pc_wdata, dut.u_core.rvfi_order);
        errors = errors + 1;
      end
      prev_pc_wdata = dut.u_core.rvfi_pc_wdata; have_prev = 1'b1;

      // (f) insn defined
      if (^dut.u_core.rvfi_insn === 1'bx) begin
        $display("[RVFI] FAIL(f): insn X at order %0d", dut.u_core.rvfi_order);
        errors = errors + 1;
      end

      // (d) insn matches the instruction actually at pc_rdata (all 32-bit here)
      if (dut.u_core.rvfi_insn !== mem_word(dut.u_core.rvfi_pc_rdata)) begin
        $display("[RVFI] FAIL(d): insn=%08x != mem@pc(%08x)=%08x (order %0d)",
                 dut.u_core.rvfi_insn, dut.u_core.rvfi_pc_rdata,
                 mem_word(dut.u_core.rvfi_pc_rdata), dut.u_core.rvfi_order);
        errors = errors + 1;
      end

    end

    // (e) on a store to modeled memory (IMEM/DRAM — not the tohost MMIO port) the
    //     committed word matches the reported wdata under the wmask. The synchronous
    //     memory takes the write on the edge that ends the retire cycle, so the array is
    //     examined one cycle later (before a following store can change it).
    st_chk <= !rst && dut.u_core.rvfi_valid && dut.u_core.rvfi_mem_wmask != 4'd0 &&
              ((dut.u_core.rvfi_mem_addr < 8192*4) ||
               (dut.u_core.rvfi_mem_addr >= 32'h8000_0000 && dut.u_core.rvfi_mem_addr < 32'h8000_0000 + 8192*4));
    st_addr <= dut.u_core.rvfi_mem_addr; st_mask <= dut.u_core.rvfi_mem_wmask;
    st_data <= dut.u_core.rvfi_mem_wdata; st_order <= dut.u_core.rvfi_order;
    if (st_chk) begin
      stores = stores + 1;
      if (apply_mask(mem_word(st_addr), st_mask) !== apply_mask(st_data, st_mask)) begin
        $display("[RVFI] FAIL(e): store mem@%08x committed=%08x wmask=%b wdata=%08x (order %0d)",
                 st_addr, mem_word(st_addr), st_mask, st_data, st_order);
        errors = errors + 1;
      end
    end
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[RVFI] retires checked=%0d, stores checked=%0d, errors=%0d",
               checked, stores, errors);
      if (errors == 0 && tohost == 32'd1 && checked > 0 && stores > 0)
        $display("RVFI: PASS");
      else $display("RVFI: FAIL");
      $finish;
    end
    if (cycle > 200000) begin $display("RVFI: FAIL (timeout)"); $finish; end
  end
endmodule
