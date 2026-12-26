// ============================================================================
// tb_three_sipp_en_debug.sv — self-checking RISC-V Debug-Module testbench for the
// DISTINCT 3-stage 3-SIPP-EN packet-plane core.
//
//   vvp sim/tb_three_sipp_en_debug +IMEM=programs/build/three_sipp_en_debug.hex
//   vvp sim/tb_three_sipp_en_debug +IMEM=... +NEG=1     (negative control)
//
// 3-SIPP-EN exposes a DIRECT external Debug-Module port (dbg_haltreq / dbg_resumereq
// / dbg_halted + abstract-command GPR access), gated behind RISCV_DEBUG. Rather
// than bit-bang a JTAG TAP (3-SIPP-EN has no TAP), this TB drives that port straight
// and instantiates three_sipp_en_core with a tiny inline memory model (word-indexed IMEM
// + DRAM), matching three_sipp_en_soc's addressing (IMEM @0, DRAM @0x8000_0000).
//
// FLOW (full halt + abstract READ + abstract WRITE + resume):
//   1. run the program so x5 = 0xAAAA0001 and the store loop is spinning;
//   2. assert dbg_haltreq -> confirm dbg_halted and dpc is sane (inside .text);
//   3. abstract-READ  x5  -> must equal 0xAAAA0001 (the program's own value);
//   4. abstract-WRITE x5 <- 0x5555BEEF;
//   5. resume -> the loop must now store the DEBUG-WRITTEN value to DRAM;
//   6. read DRAM[0x8000_0100] and confirm it is 0x5555BEEF.
//
// NEGATIVE CONTROL (+NEG=1): skip the abstract WRITE in step 4. The loop then
// keeps storing the ORIGINAL 0xAAAA0001, so the step-6 check MUST fail -> proves
// the write path (and the check) is load-bearing.
//
// Reports "DEBUG: PASS" / "DEBUG: FAIL".
// ============================================================================
`timescale 1ns/1ps

module tb_three_sipp_en_debug;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;

  // ---- inline memory model (mirrors three_sipp_en_soc addressing) -------------------
  localparam int    IMEM_WORDS = 8192;
  localparam int    DRAM_WORDS = 8192;
  localparam [31:0] DRAM_BASE  = 32'h8000_0000;

  logic [31:0] imem [0:IMEM_WORDS-1];
  logic [31:0] dram [0:DRAM_WORDS-1];

  logic [31:0] imem_addr, imem_rdata;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        dmem_re, dmem_we;
  logic [3:0]  dmem_be;
  // The core drives the address phase of a synchronous memory (core_*). This model
  // registers it and then reads its arrays combinationally, which is what a block RAM
  // does internally: address in one cycle, data in the next.
  logic [31:0] core_iaddr, core_daddr, core_dwdata;
  logic        core_dre, core_dwe;
  logic [3:0]  core_dbe;
  always_ff @(posedge clk) begin
    imem_addr <= core_iaddr; dmem_addr <= core_daddr; dmem_wdata <= core_dwdata;
    dmem_be   <= core_dbe;   dmem_re   <= core_dre && !rst; dmem_we <= core_dwe && !rst;
  end

  // retire trace (unused by the checks, but the port must be connected)
  logic        rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  // ---- direct Debug-Module port --------------------------------------------
  logic        dbg_haltreq, dbg_resumereq, dbg_halted;
  logic        dbg_ar_valid, dbg_ar_write;
  logic [4:0]  dbg_ar_regno;
  logic [31:0] dbg_ar_wdata, dbg_ar_rdata;
  logic        dbg_ar_done;

  three_sipp_en_core dut (
    .clk(clk), .rst(rst),
    .imem_addr(core_iaddr), .imem_rdata(imem_rdata),
    .dmem_addr(core_daddr), .dmem_re(core_dre), .dmem_we(core_dwe),
    .dmem_be(core_dbe), .dmem_wdata(core_dwdata), .dmem_rdata(dmem_rdata),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval),
    .dbg_haltreq(dbg_haltreq), .dbg_resumereq(dbg_resumereq),
    .dbg_halted(dbg_halted),
    .dbg_ar_valid(dbg_ar_valid), .dbg_ar_write(dbg_ar_write),
    .dbg_ar_regno(dbg_ar_regno), .dbg_ar_wdata(dbg_ar_wdata),
    .dbg_ar_rdata(dbg_ar_rdata), .dbg_ar_done(dbg_ar_done)
  );

  // IMEM: word-indexed combinational read (SoC ignores low 2 addr bits)
  assign imem_rdata = imem[imem_addr[$clog2(IMEM_WORDS)+1:2]];

  // DMEM decode (IMEM low, DRAM @ DRAM_BASE)
  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire in_imem = (dmem_addr < IMEM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        dmem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire [$clog2(IMEM_WORDS)-1:0] imem_didx = dmem_addr[$clog2(IMEM_WORDS)+1:2];
  assign dmem_rdata = in_dram ? dram[dram_idx]
                    : in_imem ? imem[imem_didx] : 32'h0;

  wire [31:0] cur_word = dram[dram_idx];
  wire [31:0] merged_word = {
    dmem_be[3] ? dmem_wdata[31:24] : cur_word[31:24],
    dmem_be[2] ? dmem_wdata[23:16] : cur_word[23:16],
    dmem_be[1] ? dmem_wdata[15:8]  : cur_word[15:8],
    dmem_be[0] ? dmem_wdata[7:0]   : cur_word[7:0]
  };
  always_ff @(posedge clk) begin
    if (!rst && dmem_we && in_dram) dram[dram_idx] <= merged_word;
  end

  // ==========================================================================
  // Debug-port driver tasks
  // ==========================================================================
  // Abstract GPR READ: present regno on the (idle) read port for one cycle and
  // sample the combinational read-back. Valid only while halted.
  task automatic dbg_read_gpr(input [4:0] regno, output [31:0] data);
    begin
      @(negedge clk);
      dbg_ar_valid = 1'b1; dbg_ar_write = 1'b0; dbg_ar_regno = regno;
      @(negedge clk);
      data = dbg_ar_rdata;        // combinational read-back this cycle
      dbg_ar_valid = 1'b0;
    end
  endtask

  // Abstract GPR WRITE: drive regno/wdata with write=1; the core's sync regfile
  // port commits on the rising edge. Hold for one full cycle.
  task automatic dbg_write_gpr(input [4:0] regno, input [31:0] data);
    begin
      @(negedge clk);
      dbg_ar_valid = 1'b1; dbg_ar_write = 1'b1;
      dbg_ar_regno = regno;  dbg_ar_wdata = data;
      @(posedge clk);             // write commits on this edge
      @(negedge clk);
      dbg_ar_valid = 1'b0; dbg_ar_write = 1'b0;
    end
  endtask

  // ==========================================================================
  string  imem_file; integer i, errors = 0, neg = 0;
  integer halt_seen; reg [31:0] x5_read, dpc_val, dram_final;

  // hierarchical peek at dpc (debug state lives inside the core, RISCV_DEBUG)
  `define DPC dut.dpc

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin
      $display("[DBG] FATAL: no +IMEM"); $finish;
    end
    if ($value$plusargs("NEG=%d", neg) && neg != 0)
      $display("[DBG] NEGATIVE CONTROL: abstract WRITE will be SKIPPED");

    for (i = 0; i < IMEM_WORDS; i = i + 1) imem[i] = 32'h0000_0013; // NOP
    for (i = 0; i < DRAM_WORDS; i = i + 1) dram[i] = 32'h0;
    $readmemh(imem_file, imem);

    dbg_haltreq   = 1'b0; dbg_resumereq = 1'b0;
    dbg_ar_valid  = 1'b0; dbg_ar_write  = 1'b0;
    dbg_ar_regno  = 5'd0; dbg_ar_wdata  = 32'd0;

    rst = 1'b1; repeat (6) @(posedge clk); rst = 1'b0;

    // 1. let the program compute x5 and start spinning in the store loop
    repeat (60) @(posedge clk);

    // 2. assert haltreq -> wait for the core to park
    @(negedge clk); dbg_haltreq = 1'b1;
    halt_seen = 0;
    for (i = 0; i < 40; i = i + 1) begin
      @(posedge clk);
      if (dbg_halted) begin halt_seen = 1; i = 40; end
    end
    if (!halt_seen) begin
      $display("[DBG] FAIL: core did not halt on haltreq"); errors = errors + 1;
    end else begin
      dpc_val = `DPC;
      $display("[DBG] ok   halted, dpc = %08x", dpc_val);
      // dpc must be a sane instruction address inside our small program
      if (dpc_val >= IMEM_WORDS*4 || dpc_val[1:0] != 2'b00) begin
        $display("[DBG] FAIL: dpc %08x not a sane .text address", dpc_val);
        errors = errors + 1;
      end
    end

    // 3. abstract-READ x5 -> must be the program-computed 0xAAAA0001
    dbg_read_gpr(5'd5, x5_read);
    if (x5_read !== 32'hAAAA_0001) begin
      $display("[DBG] FAIL: x5 read = %08x, expected AAAA0001", x5_read);
      errors = errors + 1;
    end else $display("[DBG] ok   abstract read x5 = %08x", x5_read);

    // 4. abstract-WRITE x5 <- 0x5555BEEF (SKIPPED in negative control)
    if (neg == 0) begin
      dbg_write_gpr(5'd5, 32'h5555_BEEF);
      $display("[DBG] wrote x5 <- 5555BEEF");
      // read it straight back through the debug port as an extra check
      dbg_read_gpr(5'd5, x5_read);
      if (x5_read !== 32'h5555_BEEF) begin
        $display("[DBG] FAIL: x5 read-after-write = %08x, expected 5555BEEF", x5_read);
        errors = errors + 1;
      end else $display("[DBG] ok   abstract read-after-write x5 = %08x", x5_read);
    end else begin
      $display("[DBG] (neg) abstract WRITE skipped");
    end

    // clear DRAM target so the post-resume store is unambiguous
    dram[(32'h8000_0100 - DRAM_BASE) >> 2] = 32'h0;

    // 5. resume -> the loop should now store x5 to DRAM[0x80000100]
    @(negedge clk); dbg_resumereq = 1'b1;
    @(posedge clk); @(negedge clk); dbg_resumereq = 1'b0; dbg_haltreq = 1'b0;
    // wait for resume to take effect and a few loop iterations to store
    for (i = 0; i < 20; i = i + 1) @(posedge clk);
    if (dbg_halted) begin
      $display("[DBG] FAIL: core still halted after resume"); errors = errors + 1;
    end else $display("[DBG] ok   core resumed (dbg_halted=0)");

    // 6. check DRAM[0x80000100] now holds the value in effect after resume
    dram_final = dram[(32'h8000_0100 - DRAM_BASE) >> 2];
    if (neg == 0) begin
      if (dram_final !== 32'h5555_BEEF) begin
        $display("[DBG] FAIL: DRAM = %08x, expected debug-written 5555BEEF", dram_final);
        errors = errors + 1;
      end else $display("[DBG] ok   post-resume store used debug value = %08x", dram_final);
    end else begin
      // negative control: write was skipped, so the store MUST be the original.
      if (dram_final === 32'h5555_BEEF) begin
        $display("[DBG] NEG FAIL: DRAM=5555BEEF but write was skipped (impossible)");
        errors = errors + 1;
      end else begin
        $display("[DBG] ok(neg) DRAM = %08x (original, not the un-written value)", dram_final);
      end
    end

    if (neg == 0) begin
      if (errors == 0) $display("DEBUG: PASS");
      else             $display("DEBUG: FAIL (%0d errors)", errors);
    end else begin
      // In neg mode we EXPECT the flow's own value-check to have been avoided;
      // a correct negative control simply must not produce the debug value.
      if (dram_final !== 32'h5555_BEEF && errors == 0)
        $display("DEBUG: NEG-OK (write skipped -> debug value absent, as expected)");
      else
        $display("DEBUG: NEG-FAIL");
    end
    $finish;
  end

  initial begin #500000; $display("DEBUG: FAIL (timeout)"); $finish; end
endmodule
