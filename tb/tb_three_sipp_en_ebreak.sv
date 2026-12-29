// tb_three_sipp_en_ebreak.sv - debug build: which codes halt the core. EBREAK does; EBREAK with a non-zero rd or
// rs1 field is no instruction and must not.
`timescale 1ns/1ps
module tb_three_sipp_en_ebreak;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst = 1'b1; logic [31:0] m [0:255], ia, da, dw, ir, dr; logic re, we, halted; logic [3:0] be;
  always @(posedge clk) begin ir <= m[ia[9:2]]; dr <= m[da[9:2]]; end
  three_sipp_en_core dut (.clk, .rst, .imem_addr(ia), .imem_rdata(ir), .dmem_addr(da), .dmem_re(re), .dmem_we(we), .dmem_be(be),
    .dmem_wdata(dw), .dmem_rdata(dr), .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val(),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(halted), .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0),
    .dbg_ar_regno(5'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done());
  int bad = 0;
  task automatic try(input logic [31:0] code, input logic want);
    for (int i = 0; i < 256; i++) m[i] = 32'h0000_0013;
    m[10] = code; m[20] = 32'h0000_006f;
    rst = 1'b1; repeat (5) @(negedge clk); rst = 1'b0; repeat (100) @(negedge clk);
    if (halted != want) begin bad++; $display("code %08x: halted=%0d, expected %0d", code, halted, want); end
  endtask
  initial begin
    try(32'h00100073, 1'b1); try(32'h001000f3, 1'b0); try(32'h00108073, 1'b0); try(32'h00100ff3, 1'b0); try(32'h001f8073, 1'b0); try(32'h00000073, 1'b0);
    if (bad == 0) $display("EBREAK: PASS (6 codes)"); else $display("EBREAK: FAIL (%0d of 6 codes)", bad);
    $finish;
  end
endmodule
