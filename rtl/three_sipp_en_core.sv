// ============================================================================
// three_sipp_en_core.sv — "3-SIPP-EN" (bridge): a SmartNIC / packet-plane RV32IM core.
//
// This is a DISTINCT, from-scratch RV32IM implementation — it does NOT wrap
// three_sipp_esr_core. It reuses ONLY the family's stateless combinational leaf cells
// (three_sipp_esr_alu, three_sipp_esr_muldiv, three_sipp_esr_immgen, three_sipp_esr_regfile, three_sipp_esr_branch)
// as pure math; every pipeline register, hazard/forwarding path, control-flow
// redirect and the packet datapath is original to 3-SIPP-EN.
//
// MICROARCHITECTURE (3-stage, in-order):
//   * F  (Fetch)      : PC register + IMEM read; sequential PC with 1-cycle
//                       redirect on taken branch/JAL/JALR (bubble inserted).
//   * DX (Decode+Exec): register read (with WB->DX write-first transparency and
//                       an EX->DX forwarding path), immediate/branch/ALU/muldiv
//                       compute, packet-engine compute, and DMEM address/enable
//                       generation. Multi-cycle MUL/DIV stalls DX via `busy`.
//   * W  (Writeback)  : selects ALU / MEM / PC+4 / muldiv / packet result and
//                       retires into the register file; drives the retire trace.
//
// SPECIALTY — P4 match-action / header-parse instructions in custom-0 (0x0B),
// decoded in DX and executed in 3-SIPP-EN's own datapath (NOT an MMIO peripheral):
//   * PEXT  (funct3=0) — byte-field EXTRACT with endian swap:
//         rd = the `width`-byte field of header word rs1 starting at byte
//         offset rs2[1:0], read big-endian (network order) and returned as a
//         host-endian (little-endian) zero-extended integer. width = funct7+1
//         (1..4 bytes). This is the classic NIC "pull a header field out of a
//         big-endian packet word" op.
//   * CKSUM (funct3=1) — ones'-complement CHECKSUM-STEP accumulate:
//         rd = fold16(rs1 + rs2), i.e. add the running 32-bit-ish sum, then
//         fold the carry-outs back (Internet checksum end-around carry) into a
//         16-bit result. Feed rd back as rs1 to accumulate a header.
// ============================================================================
`include "three_sipp_esr_pkg.sv"

module three_sipp_en_core
  import three_sipp_esr_pkg::*;
(
  input  logic              clk,
  input  logic              rst,

  // instruction memory (word addressed, combinational read)
  output logic [XLEN-1:0]   imem_addr,
  input  logic [XLEN-1:0]   imem_rdata,

  // data memory
  output logic [XLEN-1:0]   dmem_addr,
  output logic              dmem_re,
  output logic              dmem_we,
  output logic [3:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  input  logic [XLEN-1:0]   dmem_rdata,

  // retire trace (for the testbench)
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val

`ifdef RISCV_DEBUG
  ,
  // --------------------------------------------------------------------------
  // RISC-V external Debug-Module interface (minimal, real). Gated entirely
  // behind RISCV_DEBUG so the compliance / SoC build (which never defines it)
  // is byte-for-byte unaffected. The SoC ties these off when no DM is present.
  //
  //   dbg_haltreq   : request the core enter debug mode at the next instr
  //                   boundary (stops retiring, saves PC->dpc, parks).
  //   dbg_resumereq : while halted, restore dpc->PC and continue.
  //   dbg_halted    : 1 while the core is parked in debug mode.
  //
  // Abstract-command GPR access (valid only while dbg_halted):
  //   dbg_ar_valid  : a GPR access is requested this cycle.
  //   dbg_ar_write  : 1 = write dbg_ar_wdata into GPR dbg_ar_regno; 0 = read.
  //   dbg_ar_regno  : x0..x31 selector.
  //   dbg_ar_wdata  : write data (write path).
  //   dbg_ar_rdata  : read data (combinational GPR read while halted).
  //   dbg_ar_done   : pulses the cycle the abstract access commits.
  // --------------------------------------------------------------------------
  input  logic              dbg_haltreq,
  input  logic              dbg_resumereq,
  output logic              dbg_halted,
  input  logic              dbg_ar_valid,
  input  logic              dbg_ar_write,
  input  logic [4:0]        dbg_ar_regno,
  input  logic [XLEN-1:0]   dbg_ar_wdata,
  output logic [XLEN-1:0]   dbg_ar_rdata,
  output logic              dbg_ar_done
`endif

`ifdef RISCV_FORMAL
  ,
  // --------------------------------------------------------------------------
  // RVFI retirement port (RISC-V Formal Interface). 3-SIPP-EN is a 3-stage in-order
  // pipeline that retires at most one instruction per cycle in its W stage, so
  // a single RVFI channel is exact — no serialization needed. Every field is
  // driven from the actually-committing W-stage instruction.
  // --------------------------------------------------------------------------
  output logic              rvfi_valid,
  output logic [63:0]       rvfi_order,
  output logic [31:0]       rvfi_insn,
  output logic              rvfi_trap,
  output logic              rvfi_halt,
  output logic              rvfi_intr,
  output logic [1:0]        rvfi_mode,
  output logic [1:0]        rvfi_ixl,
  output logic [4:0]        rvfi_rs1_addr,
  output logic [4:0]        rvfi_rs2_addr,
  output logic [XLEN-1:0]   rvfi_rs1_rdata,
  output logic [XLEN-1:0]   rvfi_rs2_rdata,
  output logic [4:0]        rvfi_rd_addr,
  output logic [XLEN-1:0]   rvfi_rd_wdata,
  output logic [XLEN-1:0]   rvfi_pc_rdata,
  output logic [XLEN-1:0]   rvfi_pc_wdata,
  output logic [XLEN-1:0]   rvfi_mem_addr,
  output logic [3:0]        rvfi_mem_rmask,
  output logic [3:0]        rvfi_mem_wmask,
  output logic [XLEN-1:0]   rvfi_mem_rdata,
  output logic [XLEN-1:0]   rvfi_mem_wdata
`endif
);
  // --------------------------------------------------------------------------
  // Custom-0 opcode + packet funct3 selects
  // --------------------------------------------------------------------------
  localparam logic [6:0] OP_CUSTOM0 = 7'b0001011;   // 0x0B
  localparam logic [6:0] OP_AMO     = 7'b0101111;   // RV32 'A' atomics
  localparam logic [2:0] PKT_PEXT   = 3'b000;
  localparam logic [2:0] PKT_CKSUM  = 3'b001;
  localparam logic [2:0] PKT_MSET   = 3'b010;   // install a match-action entry
  localparam logic [2:0] PKT_MATCH  = 3'b011;   // look up an action for a key
  localparam logic [2:0] PKT_LPMSET = 3'b100;   // install a longest-prefix route
  localparam logic [2:0] PKT_LPM    = 3'b101;   // longest-prefix lookup (route)

  // ==========================================================================
  // F stage — program counter and fetch
  // ==========================================================================
  logic [XLEN-1:0] pc_f;
  logic            stall;          // freeze F/DX (muldiv in flight OR mem 2nd beat)
  logic            redirect;       // taken control transfer from DX
  logic [XLEN-1:0] redirect_pc;

  // Hardware misaligned data access (2-beat) state. A boundary-crossing load or
  // store freezes F/DX one extra cycle (mem_beat_stall) to do a 2nd memory beat
  // at addr+4, assembling {word1,word0} >> (off*8).
  logic            mem_beat_stall; // DX is driving the 1st of two misaligned beats
  logic            beat2;          // registered: DX is driving the 2nd beat
  logic [31:0]     ld_w0;          // captured low word of a misaligned load

  // RV32 'A' reservation set: LR.W arms {resv_valid, resv_addr}; SC.W / any
  // committing store clears it.
  logic            resv_valid;
  logic [XLEN-1:0] resv_addr;

`ifdef RISCV_DEBUG
  // --------------------------------------------------------------------------
  // Debug-mode state (all gated behind RISCV_DEBUG).
  //   halt_req : latched haltreq / ebreak; drains the pipe before parking.
  //   dbg_mode : parked in debug mode (halted).
  //   dpc      : saved PC of the next-to-execute instruction (resume target).
  //   dcsr_cause : 1=ebreak, 3=haltreq (RISC-V dcsr.cause encoding).
  // --------------------------------------------------------------------------
  logic            halt_req;
  logic            dbg_mode;
  logic [XLEN-1:0] dpc;
  logic [2:0]      dcsr_cause;
  assign dbg_halted = dbg_mode;
`endif

  // ---- RV32 'C' fetch state -------------------------------------------------
  // 3-SIPP-EN fetches 4-byte-aligned words (the SoC word-indexes IMEM, ignoring the
  // low 2 address bits). RVC lets a 2-byte-aligned PC land on the odd halfword,
  // and a full 32-bit instruction there straddles two fetch words. `straddle`
  // marks the 2nd fetch beat that re-reads the next aligned word; `strad_lo`
  // holds the low 16 bits captured on beat 0.
  logic            straddle;
  logic [15:0]     strad_lo;

  // During a straddle beat, fetch the NEXT aligned word (pc_f aligned + 4). The
  // SoC ignores the low 2 bits, so the aligned base is fine.
  assign imem_addr = straddle ? ({pc_f[XLEN-1:2], 2'b00} + 32'd4) : pc_f;

  // Decompress the halfword at PC (odd halfword = upper 16 bits of the word).
  wire [15:0]  fetch_half = pc_f[1] ? imem_rdata[31:16] : imem_rdata[15:0];
  wire [31:0]  c_instr32;
  wire         c_is_comp, c_illegal;
  three_sipp_esr_rvc u_rvc (
    .instr16(fetch_half), .instr32(c_instr32),
    .is_compressed(c_is_comp), .decomp_illegal(c_illegal)
  );

  // A full (non-compressed) 32-bit instruction at an odd halfword needs a 2nd
  // fetch beat to gather its high 16 bits from the next word.
  wire         need_straddle = !c_is_comp && pc_f[1] && !straddle;

  // The instruction presented to DX this cycle, and how many bytes it consumes.
  wire [31:0]  fetched_instr = straddle  ? {imem_rdata[15:0], strad_lo}
                             : c_is_comp ? c_instr32
                             :             imem_rdata;
  wire [2:0]   fetched_len   = (straddle || !c_is_comp) ? 3'd4 : 3'd2;


  // ---- fetch prediction (FETCH_PREDICT=0 to disable) -------------------------
  // JAL is followed from fetch; returns (jalr x0, 0(x1|x5)) come from a 4-entry
  // stack and are verified in execute. The stack updates only for instructions
  // handed to execute, so flushed fetches never touch it.
  localparam bit FETCH_PREDICT = 1'b1;
  logic [XLEN-1:0] ras [0:3];
  logic [1:0]      ras_sp;
  logic            x_pred;                       // execute instr already steered fetch
  logic [XLEN-1:0] x_pred_target;
  wire             f_jal  = fetched_instr[6:0] == 7'b1101111;
  wire             f_call = (f_jal || fetched_instr[6:0] == 7'b1100111) &&
                            (fetched_instr[11:7] == 5'd1 || fetched_instr[11:7] == 5'd5);
  wire             f_ret  = fetched_instr[6:0] == 7'b1100111 && fetched_instr[14:12] == 3'b000 &&
                            fetched_instr[11:7] == 5'd0 && fetched_instr[31:20] == 12'd0 &&
                            (fetched_instr[19:15] == 5'd1 || fetched_instr[19:15] == 5'd5);
  wire [XLEN-1:0]  f_jal_target = pc_f + {{12{fetched_instr[31]}}, fetched_instr[19:12],
                                        fetched_instr[20], fetched_instr[30:21], 1'b0};
  wire             f_pred = FETCH_PREDICT && (f_jal || f_ret);
  wire [XLEN-1:0]  f_pred_target = f_jal ? f_jal_target : ras[ras_sp - 2'd1];

  // DX pipeline register: the instruction currently in decode/execute.
  logic [XLEN-1:0] pc_dx;
  logic [XLEN-1:0] instr_dx;
  logic            valid_dx;       // 0 = bubble (after redirect / reset)
  logic [2:0]      ilen_dx;        // byte length of the DX instruction (2 or 4)

  // --------------------------------------------------------------------------
  // Debug freeze / resume hooks. In the compliance build (no RISCV_DEBUG) these
  // are constant 0, so the fetch always_ff below is identical to the original.
  //   dbg_freeze     : hold PC & inject a DX bubble (halting or halted).
  //   dbg_resume_now : this cycle re-point PC at dpc and leave debug mode.
  // --------------------------------------------------------------------------
`ifdef RISCV_DEBUG
  // --------------------------------------------------------------------------
  // Debug entry qualification. We only enter debug mode at a clean instruction
  // boundary: !stall (no muldiv in flight, no misaligned/AMO 2nd beat pending),
  // and not in the middle of an RVC straddle fetch. On the entry cycle the DX
  // instruction is squashed (bubbled) and never retires, so it is the resume
  // target: dpc <= pc_dx. The W-stage instruction behind it still commits.
  //
  //   ebreak-in-debug: an EBREAK executed while NOT already halted also enters
  //   debug (dcsr.cause = 1). haltreq (external) gives dcsr.cause = 3.
  // --------------------------------------------------------------------------
  wire is_ebreak    = valid_dx && (opcode == OP_SYSTEM) && (funct3 == 3'b000) &&
                      (instr_dx[31:20] == 12'h001);
  wire dbg_boundary = !stall && !straddle;
  wire dbg_enter    = ~dbg_mode & dbg_boundary & (dbg_haltreq | is_ebreak);

  wire dbg_freeze     = halt_req | dbg_mode | dbg_enter;
  wire dbg_resume_now = dbg_mode & dbg_resumereq;

  always_ff @(posedge clk) begin
    if (rst) begin
      halt_req   <= 1'b0;
      dbg_mode   <= 1'b0;
      dpc        <= 32'h0;
      dcsr_cause <= 3'd0;
    end else if (dbg_enter) begin
      // enter debug: park, save the squashed DX instruction's PC, record cause.
      dbg_mode   <= 1'b1;
      halt_req   <= 1'b0;
      dpc        <= pc_dx;
      dcsr_cause <= is_ebreak ? 3'd1 : 3'd3;   // 1=ebreak, 3=haltreq
    end else if (dbg_resume_now) begin
      // resume: leave debug mode; fetch FSM re-points PC at dpc this cycle.
      dbg_mode   <= 1'b0;
      halt_req   <= 1'b0;
    end
  end
`else
  wire dbg_freeze     = 1'b0;
  wire dbg_resume_now = 1'b0;
`endif

  always_ff @(posedge clk) begin
    if (rst) begin
      pc_f     <= 32'h0;
      pc_dx    <= 32'h0;
      instr_dx <= 32'h0000_0013;   // NOP (addi x0,x0,0)
      valid_dx <= 1'b0;
      ilen_dx  <= 3'd4;
      straddle <= 1'b0;
      strad_lo <= 16'h0;
      ras_sp   <= 2'd0;
      x_pred   <= 1'b0;
    end else if (!stall) begin
      // advance DX from what F presents this cycle
`ifdef RISCV_DEBUG
      if (dbg_resume_now) begin
        // leaving debug mode: refetch at the saved dpc, bubble DX.
        pc_f     <= dpc;
        instr_dx <= 32'h0000_0013;
        valid_dx <= 1'b0;
        straddle <= 1'b0;
      end else if (dbg_freeze) begin
        // halting or halted: hold PC, inject a bubble so nothing new retires.
        instr_dx <= 32'h0000_0013;
        valid_dx <= 1'b0;
        straddle <= 1'b0;
      end else
`endif
      if (redirect) begin
        // the taken transfer's target is fetched next; kill the in-flight fetch
        pc_f     <= redirect_pc;
        instr_dx <= 32'h0000_0013; // bubble
        valid_dx <= 1'b0;
        straddle <= 1'b0;
      end else if (need_straddle) begin
        // capture the low half; next cycle re-reads the next aligned word.
        strad_lo <= imem_rdata[31:16];
        straddle <= 1'b1;
        valid_dx <= 1'b0;          // bubble this cycle (no instruction retires)
      end else begin
        pc_f     <= f_pred ? f_pred_target : pc_f + {29'd0, fetched_len};
        x_pred        <= f_pred;
        x_pred_target <= f_pred_target;
        if (f_call)     begin ras[ras_sp] <= pc_f + {29'd0, fetched_len}; ras_sp <= ras_sp + 2'd1; end
        else if (f_ret) ras_sp <= ras_sp - 2'd1;
        pc_dx    <= pc_f;
        instr_dx <= fetched_instr;
        valid_dx <= 1'b1;
        ilen_dx  <= fetched_len;
        straddle <= 1'b0;
      end
    end
    // when stalled: hold pc_f, pc_dx, instr_dx, valid_dx, straddle state
  end

  // ==========================================================================
  // DX stage — decode
  // ==========================================================================
  wire [6:0] opcode = instr_dx[6:0];
  wire [4:0] rs1_a  = instr_dx[19:15];
  wire [4:0] rs2_a  = instr_dx[24:20];
  wire [4:0] rd_a   = instr_dx[11:7];
  wire [2:0] funct3 = instr_dx[14:12];
  wire [6:0] funct7 = instr_dx[31:25];

  // immediates (shared leaf cell)
  wire [XLEN-1:0] imm_i, imm_s, imm_b, imm_u, imm_j;
  three_sipp_esr_immgen u_imm (
    .instr(instr_dx), .imm_i(imm_i), .imm_s(imm_s),
    .imm_b(imm_b), .imm_u(imm_u), .imm_j(imm_j)
  );

  // decode groups
  wire is_lui    = (opcode == OP_LUI);
  wire is_auipc  = (opcode == OP_AUIPC);
  wire is_jal    = (opcode == OP_JAL);
  wire is_jalr   = (opcode == OP_JALR);
  wire is_branch = (opcode == OP_BRANCH);
  wire is_load   = (opcode == OP_LOAD);
  wire is_store  = (opcode == OP_STORE);
  wire is_opimm  = (opcode == OP_OPIMM);
  wire is_op     = (opcode == OP_OP);
  wire is_system = (opcode == OP_SYSTEM);
  wire is_fence  = (opcode == OP_FENCE);
  wire is_custom = (opcode == OP_CUSTOM0);

  // M-extension: OP with funct7 == 0000001
  wire is_muldiv = is_op && (funct7 == 7'b0000001);

  // --------------------------------------------------------------------------
  // RV32 'A' (atomics) decode. AMO opcode 0101111, funct3=010 (word). The 5-bit
  // funct5 (instr[31:27]) selects the operation. Address = rs1; SC/AMO data =
  // rs2; rd = old memory (LR loaded word / AMO<op> old word / SC 0=ok,1=fail).
  // --------------------------------------------------------------------------
  wire       is_amo     = (opcode == OP_AMO) && (funct3 == 3'b010);
  wire [4:0] amo_f5     = instr_dx[31:27];
  wire       is_lr      = is_amo && (amo_f5 == 5'b00010);   // LR.W
  wire       is_sc      = is_amo && (amo_f5 == 5'b00011);   // SC.W
  wire       is_amo_rmw = is_amo && !is_lr && !is_sc;       // AMO<op>.W

  // packet ops
  wire is_pext   = is_custom && (funct3 == PKT_PEXT);
  wire is_cksum  = is_custom && (funct3 == PKT_CKSUM);
  wire is_mset   = is_custom && (funct3 == PKT_MSET);
  wire is_match  = is_custom && (funct3 == PKT_MATCH);
  wire is_lpmset = is_custom && (funct3 == PKT_LPMSET);
  wire is_lpm    = is_custom && (funct3 == PKT_LPM);

  // does this instruction write a register?
  wire rd_we_dx = valid_dx && (rd_a != 5'd0) &&
                  (is_lui | is_auipc | is_jal | is_jalr | is_load |
                   is_opimm | is_op | is_custom | is_amo);

  // --------------------------------------------------------------------------
  // Register file (shared leaf) — transparency DISABLED. 3-SIPP-EN retires in a
  // genuine separate W stage (registered), and forwards W->DX explicitly. Using
  // the regfile's write-first path here would let the DX instruction forward its
  // OWN result into its own operand read whenever rd == rs1/rs2, forming a
  // combinational self-loop; the true W register below breaks that.
  // --------------------------------------------------------------------------
  logic            w_we;      // W-stage: writes regfile this edge
  logic [4:0]      w_rd;
  logic [XLEN-1:0] w_val;

  wire [XLEN-1:0] rf_rd1, rf_rd2;

  // --------------------------------------------------------------------------
  // Debug abstract GPR access steals the (otherwise idle) regfile ports while
  // halted. Read: drive ra1 with the abstract regno so rf_rd1 combinationally
  // presents the GPR (routed to dbg_ar_rdata). Write: mux the sync write port
  // to the abstract write. In the compliance build these effective wires equal
  // the normal signals, so u_rf sees exactly the original connections.
  // --------------------------------------------------------------------------
`ifdef RISCV_DEBUG
  wire            dbg_gpr_rd = dbg_mode && dbg_ar_valid && !dbg_ar_write;
  wire            dbg_gpr_we = dbg_mode && dbg_ar_valid &&  dbg_ar_write;
  wire [4:0]      rf_ra1_eff = dbg_gpr_rd ? dbg_ar_regno : rs1_a;
  wire            rf_we_eff  = dbg_gpr_we | w_we;
  wire [4:0]      rf_wa_eff  = dbg_gpr_we ? dbg_ar_regno : w_rd;
  wire [XLEN-1:0] rf_wd_eff  = dbg_gpr_we ? dbg_ar_wdata : w_val;
  assign dbg_ar_rdata = rf_rd1;                 // GPR read-back (ra1 = regno)
  assign dbg_ar_done  = dbg_mode && dbg_ar_valid;
`else
  wire [4:0]      rf_ra1_eff = rs1_a;
  wire            rf_we_eff  = w_we;
  wire [4:0]      rf_wa_eff  = w_rd;
  wire [XLEN-1:0] rf_wd_eff  = w_val;
`endif

  three_sipp_esr_regfile #(.WRITE_FIRST(0)) u_rf (
    .clk(clk),
    .ra1(rf_ra1_eff), .ra2(rs2_a),
    .rd1(rf_rd1), .rd2(rf_rd2),
    .we(rf_we_eff), .wa(rf_wa_eff), .wd(rf_wd_eff)
  );

  // --------------------------------------------------------------------------
  // W->DX forwarding. The producer that just left DX sits in the W register
  // (w_*, a registered value from a PRIOR instruction) and is written to the
  // regfile on this same edge. A dependent DX instruction reads the regfile
  // (which, with transparency off, still shows the OLD value this cycle), so we
  // forward w_val when it targets rs1/rs2. No self-loop: w_val is registered.
  // --------------------------------------------------------------------------
  wire fwd_w1 = w_we && (w_rd != 5'd0) && (w_rd == rs1_a);
  wire fwd_w2 = w_we && (w_rd != 5'd0) && (w_rd == rs2_a);
  wire [XLEN-1:0] rs1_val = fwd_w1 ? w_val : rf_rd1;
  wire [XLEN-1:0] rs2_val = fwd_w2 ? w_val : rf_rd2;

  // ==========================================================================
  // DX stage — execute
  // ==========================================================================

  // ---- ALU operand & op selection -----------------------------------------
  alu_op_e alu_op;
  logic [XLEN-1:0] alu_a, alu_b;
  wire  [XLEN-1:0] alu_y;

  // decode the base ALU op from funct3/funct7 for OP / OP-IMM
  function automatic alu_op_e dec_alu(input logic is_reg,
                                      input logic [2:0] f3,
                                      input logic [6:0] f7);
    unique case (f3)
      3'b000: if (is_reg && f7[5]) dec_alu = ALU_SUB; else dec_alu = ALU_ADD;
      3'b001: dec_alu = ALU_SLL;
      3'b010: dec_alu = ALU_SLT;
      3'b011: dec_alu = ALU_SLTU;
      3'b100: dec_alu = ALU_XOR;
      3'b101: if (f7[5]) dec_alu = ALU_SRA; else dec_alu = ALU_SRL;
      3'b110: dec_alu = ALU_OR;
      default: dec_alu = ALU_AND;
    endcase
  endfunction

  always_comb begin
    // defaults
    alu_op = ALU_ADD;
    alu_a  = rs1_val;
    alu_b  = rs2_val;
    unique case (1'b1)
      is_lui   : begin alu_op = ALU_PASS_B; alu_a = 32'h0;  alu_b = imm_u; end
      is_auipc : begin alu_op = ALU_ADD;    alu_a = pc_dx;  alu_b = imm_u; end
      is_load,
      is_jalr  : begin alu_op = ALU_ADD;    alu_a = rs1_val; alu_b = imm_i; end
      is_store : begin alu_op = ALU_ADD;    alu_a = rs1_val; alu_b = imm_s; end
      is_opimm : begin alu_op = dec_alu(1'b0, funct3, funct7);
                       alu_a = rs1_val;
                       // shift-immediates use shamt in imm[4:0]; ALU reads b[4:0]
                       alu_b = imm_i; end
      is_op    : begin alu_op = dec_alu(1'b1, funct3, funct7);
                       alu_a = rs1_val; alu_b = rs2_val; end
      default  : begin alu_op = ALU_ADD; alu_a = rs1_val; alu_b = rs2_val; end
    endcase
  end

  three_sipp_esr_alu u_alu (.op(alu_op), .a(alu_a), .b(alu_b), .y(alu_y));

  // ---- branch comparator (shared leaf) ------------------------------------
  br_op_e br_op;
  always_comb unique case (funct3)
    3'b000:  br_op = BR_EQ;
    3'b001:  br_op = BR_NE;
    3'b100:  br_op = BR_LT;
    3'b101:  br_op = BR_GE;
    3'b110:  br_op = BR_LTU;
    3'b111:  br_op = BR_GEU;
    default: br_op = BR_NONE;
  endcase

  wire br_taken;
  three_sipp_esr_branch u_br (.br_op(br_op), .a(rs1_val), .b(rs2_val), .taken(br_taken));

  // ---- multiply / divide (shared leaf, multi-cycle) ------------------------
  md_op_e md_op;
  always_comb unique case (funct3)
    3'b000:  md_op = MD_MUL;
    3'b001:  md_op = MD_MULH;
    3'b010:  md_op = MD_MULHSU;
    3'b011:  md_op = MD_MULHU;
    3'b100:  md_op = MD_DIV;
    3'b101:  md_op = MD_DIVU;
    3'b110:  md_op = MD_REM;
    default: md_op = MD_REMU;
  endcase

  // muldiv sequencing: kick off on entry, hold DX until done.
  logic md_inflight;
  logic md_start;
  wire  md_busy, md_done;
  wire [XLEN-1:0] md_result;

  three_sipp_esr_muldiv u_md (
    .clk(clk), .rst(rst),
    .start(md_start), .op(md_op),
    .a(rs1_val), .b(rs2_val),
    .busy(md_busy), .done(md_done), .result(md_result)
  );

  // Start the unit the first cycle a muldiv sits in DX; stall while it runs.
  assign md_start = is_muldiv && valid_dx && !md_inflight && !redirect;

  always_ff @(posedge clk) begin
    if (rst)            md_inflight <= 1'b0;
    else if (md_start)  md_inflight <= 1'b1;
    else if (md_done)   md_inflight <= 1'b0;
  end

  // stall the front of the pipe while a muldiv has not produced its result,
  // OR while a misaligned data access is doing its 1st (of two) memory beats.
  wire md_stall_w = is_muldiv && valid_dx && !md_done;
  assign stall = md_stall_w || mem_beat_stall;

  // ==========================================================================
  // SPECIALTY DATAPATH — packet-processing execute units
  // ==========================================================================

  // ---- PEXT: byte-field extract with endian swap --------------------------
  // rs1 holds a big-endian (network order) header word: byte 0 = rs1[31:24],
  // byte 1 = rs1[23:16], byte 2 = rs1[15:8], byte 3 = rs1[7:0]. We pull `width`
  // consecutive bytes starting at byte offset `off` (rs2[1:0]) and assemble them
  // as a host little-endian integer (first network byte = most significant of
  // the field). width = funct7[1:0]+1 (1..4 bytes); an over-read past byte 3 is
  // clamped to zero bytes (well-defined, never X).
  wire [1:0] pext_off   = rs1_val_off(rs2_val);      // starting byte offset
  wire [2:0] pext_width = {1'b0, funct7[1:0]} + 3'd1; // 1..4 bytes

  function automatic [1:0] rs1_val_off(input [XLEN-1:0] v);
    rs1_val_off = v[1:0];
  endfunction

  // network-order byte lanes of rs1
  wire [7:0] nb0 = rs1_val[31:24];   // network byte 0
  wire [7:0] nb1 = rs1_val[23:16];   // network byte 1
  wire [7:0] nb2 = rs1_val[15:8];    // network byte 2
  wire [7:0] nb3 = rs1_val[7:0];     // network byte 3

  function automatic [7:0] netbyte(input [1:0] idx,
                                   input [7:0] b0, input [7:0] b1,
                                   input [7:0] b2, input [7:0] b3);
    unique case (idx)
      2'd0: netbyte = b0;
      2'd1: netbyte = b1;
      2'd2: netbyte = b2;
      default: netbyte = b3;
    endcase
  endfunction

  // gather up to 4 bytes beginning at pext_off; bytes that fall past index 3
  // (or beyond the requested width) contribute zero. The first gathered network
  // byte is the most significant byte of the field (host-endian integer view).
  logic [31:0] pext_result;
  always_comb begin
    logic [7:0] g0, g1, g2, g3;   // gathered bytes, g0 = first network byte
    // in-range flags for each of the up-to-4 gathered positions
    logic [2:0] p0, p1, p2, p3;   // absolute byte positions
    p0 = {1'b0, pext_off};
    p1 = p0 + 3'd1;
    p2 = p0 + 3'd2;
    p3 = p0 + 3'd3;

    g0 = (pext_width > 3'd0 && p0 < 3'd4) ? netbyte(p0[1:0], nb0, nb1, nb2, nb3) : 8'h00;
    g1 = (pext_width > 3'd1 && p1 < 3'd4) ? netbyte(p1[1:0], nb0, nb1, nb2, nb3) : 8'h00;
    g2 = (pext_width > 3'd2 && p2 < 3'd4) ? netbyte(p2[1:0], nb0, nb1, nb2, nb3) : 8'h00;
    g3 = (pext_width > 3'd3 && p3 < 3'd4) ? netbyte(p3[1:0], nb0, nb1, nb2, nb3) : 8'h00;

    // assemble as a big-endian field -> host integer:
    //   width 1 -> value = g0
    //   width 2 -> value = {g0, g1}
    //   width 3 -> value = {g0, g1, g2}
    //   width 4 -> value = {g0, g1, g2, g3}
    unique case (pext_width)
      3'd1:    pext_result = {24'h0, g0};
      3'd2:    pext_result = {16'h0, g0, g1};
      3'd3:    pext_result = {8'h0,  g0, g1, g2};
      default: pext_result = {g0, g1, g2, g3};
    endcase
  end

  // ---- CKSUM: ones'-complement checksum-step (Internet end-around carry) ---
  // sum = rs1 + rs2 (each a partial 16-bit-ish running checksum); fold the top
  // 16 bits back into the low 16 (twice, to absorb the fold's own carry) to
  // produce the 16-bit ones'-complement running sum. Feed the result back as
  // rs1 to accumulate a header word by word.
  wire [31:0] ck_raw   = rs1_val + rs2_val;
  wire [16:0] ck_fold1 = ck_raw[15:0] + ck_raw[31:16];
  wire [15:0] ck_result = ck_fold1[15:0] + ck_fold1[16];

  // ---- MATCH-ACTION TABLE: a small on-core key->action table -----------------
  // The canonical P4 "table": a handful of exact-match rules that classify a
  // packet-field key and return the rule's action, with a well-defined miss.
  //
  //   MSET  rd, rs1, rs2  (funct3=2, funct7[1:0]=slot 0..3)
  //         install entry: slot[funct7[1:0]] = {valid=1, key=rs1[15:0],
  //         action=rs2[15:0]}. rd = the slot index written (0..3).
  //
  //   MATCH rd, rs1, rs2  (funct3=3)  — rs2 unused
  //         look up rs1[15:0] against all valid entries (first match wins, low
  //         slot priority). rd = HIT ? {1'b1<<16 | action16} : 0 (MISS -> 0,
  //         with the hit flag bit[16] clear, so 0 unambiguously means "no rule").
  localparam int MA_ENTRIES = 4;
  logic            ma_valid [0:MA_ENTRIES-1];
  logic [15:0]     ma_key   [0:MA_ENTRIES-1];
  logic [15:0]     ma_act   [0:MA_ENTRIES-1];

  wire [1:0]  mset_slot = funct7[1:0];
  wire [15:0] match_key = rs1_val[15:0];

  // installs commit in DX (like a store): only when the MSET actually retires.
  wire ma_install = is_mset && valid_dx && !stall && !redirect;

  always_ff @(posedge clk) begin
    if (rst) begin
      for (int i = 0; i < MA_ENTRIES; i++) ma_valid[i] <= 1'b0;
    end else if (ma_install) begin
      ma_valid[mset_slot] <= 1'b1;
      ma_key  [mset_slot] <= rs1_val[15:0];
      ma_act  [mset_slot] <= rs2_val[15:0];
    end
  end

  // combinational priority lookup (low slot wins)
  logic        ma_hit;
  logic [15:0] ma_hit_act;
  always_comb begin
    ma_hit     = 1'b0;
    ma_hit_act = 16'h0;
    for (int i = MA_ENTRIES-1; i >= 0; i--) begin
      if (ma_valid[i] && (ma_key[i] == match_key)) begin
        ma_hit     = 1'b1;
        ma_hit_act = ma_act[i];
      end
    end
  end

  // MATCH result: hit -> {1'b1, action}; miss -> 0 (bit16 = hit flag).
  wire [31:0] match_result = ma_hit ? {15'h0, 1'b1, ma_hit_act} : 32'h0;
  // MSET result: the slot index written back (handy to chain installs).
  wire [31:0] mset_result  = {30'h0, mset_slot};

  // ---- 2nd TABLE STAGE: LONGEST-PREFIX-MATCH (LPM) route table --------------
  // The second stage of the parse->match->action pipeline is a routing-style
  // longest-prefix-match table: a lookup key is compared against a set of
  // {prefix, prefix-length} rules and the LONGEST matching prefix wins (the
  // classic IP forwarding-table / next-hop lookup). Unlike the exact-match
  // stage above (first valid slot wins), LPM resolves overlapping routes by
  // specificity, so a /32 host route beats a /24 subnet beats a /0 default.
  //
  //   LPMSET rd, rs1, rs2  (funct3=4, funct7[1:0]=slot 0..3)
  //         install route: slot[funct7[1:0]] = {valid=1, prefix=rs1[31:0],
  //         plen=rs2[5:0] (0..32), nexthop=rs2[31:16]}. A masked prefix is
  //         stored so lookups only compare the top `plen` bits. rd = slot idx.
  //
  //   LPM   rd, rs1, rs2  (funct3=5)  — rs2 unused
  //         look up rs1[31:0]; among all valid routes whose top `plen` bits
  //         equal the key's, the one with the greatest plen wins. rd =
  //         HIT ? {1'b1<<16 | nexthop16} : 0 (MISS/no-route -> 0, bit16 clear).
  //         A plen==0 route is a valid default that matches everything.
  localparam int LPM_ENTRIES = 4;
  logic            lpm_valid [0:LPM_ENTRIES-1];
  logic [31:0]     lpm_pfx   [0:LPM_ENTRIES-1];  // stored already masked
  logic [5:0]      lpm_plen  [0:LPM_ENTRIES-1];  // 0..32
  logic [15:0]     lpm_nh    [0:LPM_ENTRIES-1];

  wire [1:0]  lpmset_slot = funct7[1:0];
  wire [5:0]  lpmset_plen = rs2_val[5:0];
  wire [15:0] lpmset_nh   = rs2_val[31:16];
  wire [31:0] lpm_key     = rs1_val;

  // Build a top-`plen`-bits mask: plen 0 -> 0x0, plen 32 -> 0xFFFFFFFF. Bits are
  // numbered MSB-first (network prefix), so mask = ~(2^(32-plen) - 1), with the
  // plen==0 and plen>=32 ends handled explicitly to avoid a 32-bit shift edge.
  function automatic [31:0] plen_mask(input [5:0] plen);
    if (plen == 6'd0)        plen_mask = 32'h0000_0000;
    else if (plen >= 6'd32)  plen_mask = 32'hFFFF_FFFF;
    else                     plen_mask = ~((32'h1 << (6'd32 - plen)) - 32'h1);
  endfunction

  // installs commit in DX exactly like MSET (only when the op actually retires).
  wire lpm_install = is_lpmset && valid_dx && !stall && !redirect;

  always_ff @(posedge clk) begin
    if (rst) begin
      for (int i = 0; i < LPM_ENTRIES; i++) lpm_valid[i] <= 1'b0;
    end else if (lpm_install) begin
      lpm_valid[lpmset_slot] <= 1'b1;
      lpm_pfx  [lpmset_slot] <= lpm_key & plen_mask(lpmset_plen);
      lpm_plen [lpmset_slot] <= (lpmset_plen > 6'd32) ? 6'd32 : lpmset_plen;
      lpm_nh   [lpmset_slot] <= lpmset_nh;
    end
  end

  // Combinational longest-prefix lookup: a route matches when the key, masked to
  // that route's plen, equals the stored (already-masked) prefix. Among matches,
  // keep the one with the greatest plen (ties broken by low slot, deterministic).
  logic        lpm_hit;
  logic [15:0] lpm_hit_nh;
  logic [5:0]  lpm_best_plen;
  always_comb begin
    lpm_hit       = 1'b0;
    lpm_hit_nh    = 16'h0;
    lpm_best_plen = 6'd0;
    for (int i = 0; i < LPM_ENTRIES; i++) begin
      if (lpm_valid[i] &&
          ((lpm_key & plen_mask(lpm_plen[i])) == lpm_pfx[i])) begin
        // strictly-greater keeps low-slot priority on a plen tie
        if (!lpm_hit || (lpm_plen[i] > lpm_best_plen)) begin
          lpm_hit       = 1'b1;
          lpm_best_plen = lpm_plen[i];
          lpm_hit_nh    = lpm_nh[i];
        end
      end
    end
  end

  // LPM result: hit -> {1'b1, nexthop}; miss -> 0 (bit16 = hit flag).
  wire [31:0] lpm_result    = lpm_hit ? {15'h0, 1'b1, lpm_hit_nh} : 32'h0;
  // LPMSET result: the slot index written back.
  wire [31:0] lpmset_result = {30'h0, lpmset_slot};

  // ==========================================================================
  // DMEM address / control (loads & stores computed in DX, used in W for LOAD)
  // ==========================================================================
  wire [XLEN-1:0] mem_addr = alu_y;            // base+imm (ADD path above)
  wire [1:0]      byte_off = mem_addr[1:0];

  // mem_width: 0 = byte, 1 = half, 2 = word (from funct3[1:0])
  wire [1:0] mem_width = funct3[1:0];

  // A data access crosses a word boundary when: a word access at off != 0, or a
  // half access at off == 3. (Bytes never cross; word-aligned/half-aligned don't.)
  wire       mem_active = (is_load || is_store) && valid_dx;
  wire       mem_mis    = mem_active &&
                          ((mem_width == 2'd2 && byte_off != 2'b00) ||
                           (mem_width == 2'd1 && byte_off == 2'b11));

  // ==========================================================================
  // RV32 'A' atomics — DX-stage read-modify-write, reusing the 2-beat machinery.
  //   * The AMO address is rs1 (word-aligned in all conforming programs).
  //   * LR.W       : a single load beat that ARMS the reservation.
  //   * SC.W       : a single store beat that fires only if the reservation is
  //                  still valid & matches; rd = 0 (ok) / 1 (fail).
  //   * AMO<op>.W  : beat0 loads the old word into ld_w0, beat2 stores op(old,rs2).
  // The read-modify-write freezes F/DX for its extra beat exactly like a
  // misaligned access (amo_rmw_b1 == the load beat).
  // ==========================================================================
  wire [XLEN-1:0] amo_addr_al = {rs1_val[XLEN-1:2], 2'b00};
  wire            amo_here    = is_amo && valid_dx;
  wire            sc_ok       = resv_valid && (resv_addr == amo_addr_al);
  wire            amo_rmw_b1  = amo_here && is_amo_rmw && !beat2;  // load beat
  wire            amo_rmw_b2  = amo_here && is_amo_rmw && beat2;   // store beat

  // AMO<op> compute over the loaded old word (ld_w0) and rs2.
  logic [XLEN-1:0] amo_res;
  always_comb unique case (amo_f5)
    5'b00001: amo_res = rs2_val;                                              // SWAP
    5'b00000: amo_res = ld_w0 + rs2_val;                                      // ADD
    5'b00100: amo_res = ld_w0 ^ rs2_val;                                      // XOR
    5'b01100: amo_res = ld_w0 & rs2_val;                                      // AND
    5'b01000: amo_res = ld_w0 | rs2_val;                                      // OR
    5'b10000: amo_res = ($signed(ld_w0) < $signed(rs2_val)) ? ld_w0 : rs2_val; // MIN
    5'b10100: amo_res = ($signed(ld_w0) > $signed(rs2_val)) ? ld_w0 : rs2_val; // MAX
    5'b11000: amo_res = (ld_w0 < rs2_val) ? ld_w0 : rs2_val;                  // MINU
    5'b11100: amo_res = (ld_w0 > rs2_val) ? ld_w0 : rs2_val;                  // MAXU
    default:  amo_res = rs2_val;
  endcase

  // Freeze one extra cycle for the misaligned 1st beat OR the AMO RMW load beat
  // (not gated by md_stall_w: a memory/AMO op is never a muldiv).
  assign mem_beat_stall = (mem_mis && !beat2) || amo_rmw_b1;

  // 2-beat sequencer: capture the low word on beat0, drive the high word on beat2.
  // The AMO RMW load beat (amo_rmw_b1) is folded into mem_beat_stall, so ld_w0
  // also captures the AMO "old word" here.
  always_ff @(posedge clk) begin
    if (rst) begin
      beat2 <= 1'b0;
      ld_w0 <= 32'b0;
    end else begin
      if (mem_beat_stall) ld_w0 <= dmem_rdata;  // low word captured this beat
      beat2 <= mem_beat_stall;                  // next cycle drives the 2nd beat
    end
  end

  // Reservation set update. LR arms it (to the aligned AMO address); SC clears
  // it; any ordinary committing store also clears it (conservative, matches the
  // spec's "any store may clear the reservation"). Guard on the op actually
  // retiring/committing (its cycle in DX, not a held stall of a different op).
  always_ff @(posedge clk) begin
    if (rst) begin
      resv_valid <= 1'b0;
    end else if (amo_here && is_lr) begin
      resv_valid <= 1'b1;
      resv_addr  <= amo_addr_al;
    end else if (amo_here && is_sc) begin
      resv_valid <= 1'b0;                        // SC always clears the reservation
    end else if (is_store && valid_dx && !redirect && !beat2) begin
      resv_valid <= 1'b0;                        // ordinary store clears it too
    end
  end

  // store magnitude (right-justified) recovered from rs2, placed into an 8-byte
  // window at the byte offset: low word written on beat0, high word on beat2.
  wire [31:0] st_raw = (mem_width == 2'd0) ? {24'b0, rs2_val[7:0]}  :
                       (mem_width == 2'd1) ? {16'b0, rs2_val[15:0]} :
                                             rs2_val;
  wire [63:0] st_win = {32'b0, st_raw} << {byte_off, 3'b000};
  wire [7:0]  be_win = (((mem_width == 2'd0) ? 8'h01 :
                         (mem_width == 2'd1) ? 8'h03 : 8'h0F)) << byte_off;

  // aligned word base; the SoC ignores dmem_addr[1:0] and word-indexes.
  wire [XLEN-1:0] mem_addr_al = {mem_addr[XLEN-1:2], 2'b00};

  // A store commits on both beats; a misaligned store must NOT be blocked by the
  // beat freeze (that freeze is what gives us the 2nd cycle), so gate on the
  // memory op being present rather than on !stall.
  wire do_store = is_store && valid_dx && !redirect;
  wire do_load  = is_load  && valid_dx;

  // AMO memory beats:
  //   * read  on the LR load or the RMW load beat (amo_rmw_b1);
  //   * write on a successful SC or the RMW store beat (amo_rmw_b2), full word.
  wire amo_do_load  = amo_here && (is_lr || amo_rmw_b1);
  wire amo_do_store = amo_here && ((is_sc && sc_ok) || amo_rmw_b2);
  wire [31:0] amo_wdata = amo_rmw_b2 ? amo_res : rs2_val;   // RMW result / SC data

  assign dmem_addr  = amo_here ? amo_addr_al
                               : mem_addr_al + (beat2 ? 32'd4 : 32'd0);
  assign dmem_re    = amo_here ? amo_do_load  : do_load;
  assign dmem_we    = amo_here ? amo_do_store : do_store;
  assign dmem_be    = amo_here ? 4'b1111
                               : (beat2 ? be_win[7:4] : be_win[3:0]);
  assign dmem_wdata = amo_here ? amo_wdata
                               : (beat2 ? st_win[63:32] : st_win[31:0]);

  // load assembly: {word1, word0} >> off*8, then width-extract. On a single-beat
  // (aligned) access word1 is unused and off selects within the one word.
  wire [63:0] ld_comb = beat2 ? {dmem_rdata, ld_w0} : {32'b0, dmem_rdata};
  wire [63:0] ld_sh   = ld_comb >> {byte_off, 3'b000};
  wire [7:0]  lb_byte = ld_sh[7:0];
  wire [15:0] lh_half = ld_sh[15:0];
  logic [XLEN-1:0] load_result;
  always_comb begin
    unique case (funct3)
      3'b000:  load_result = {{24{lb_byte[7]}},  lb_byte};  // LB
      3'b001:  load_result = {{16{lh_half[15]}}, lh_half};  // LH
      3'b100:  load_result = {24'h0, lb_byte};              // LBU
      3'b101:  load_result = {16'h0, lh_half};              // LHU
      default: load_result = ld_sh[31:0];                   // LW
    endcase
  end

  // ==========================================================================
  // Control-flow redirect (computed in DX; 1-cycle bubble)
  // ==========================================================================
  wire [XLEN-1:0] jalr_target = (rs1_val + imm_i) & ~32'h1;
  wire            take_branch = is_branch && br_taken;
  wire            take_jump   = is_jal || is_jalr;

  // flush only if fetch did not already go to the right place
  wire xfer    = valid_dx && !stall && (take_branch || take_jump);
  wire pred_ok = x_pred && (is_jal || (is_jalr && jalr_target == x_pred_target));
  assign redirect    = xfer && !pred_ok;
  assign redirect_pc = is_jalr ? jalr_target :
                       is_jal  ? (pc_dx + imm_j) :
                                 (pc_dx + imm_b);

  // ==========================================================================
  // Writeback source select
  // ==========================================================================
  logic [XLEN-1:0] dx_result;   // non-memory, non-muldiv result computed in DX
  always_comb begin
    unique case (1'b1)
      is_jal, is_jalr : dx_result = pc_dx + {29'd0, ilen_dx};  // link = pc + ilen (2 or 4)
      is_pext         : dx_result = pext_result;
      is_cksum        : dx_result = {16'h0, ck_result};
      is_mset         : dx_result = mset_result;
      is_match        : dx_result = match_result;
      is_lpmset       : dx_result = lpmset_result;
      is_lpm          : dx_result = lpm_result;
      default         : dx_result = alu_y;   // LUI/AUIPC/OP/OP-IMM
    endcase
  end

  // dx_retire: the DX instruction completes this cycle (not a bubble, not
  // stalled on a multi-cycle muldiv). Its result is captured into the W stage.
  wire dx_retire = valid_dx && !stall;

  // AMO writeback: LR -> the loaded word (combinational dmem_rdata in its single
  // DX cycle); SC -> 0 (ok) / 1 (fail); AMO<op> -> the old word (ld_w0, captured
  // on beat0 and read here in the beat2 retire cycle).
  wire [XLEN-1:0] amo_wb = is_lr ? dmem_rdata
                         : is_sc ? (sc_ok ? 32'd0 : 32'd1)
                         :         ld_w0;

  // result computed/selected in DX (load data & muldiv result are available in
  // the DX cycle: DMEM is combinational, muldiv is done when !stall).
  logic [XLEN-1:0] dx_wb_value;
  always_comb begin
    if (is_amo)         dx_wb_value = amo_wb;
    else if (is_load)   dx_wb_value = load_result;
    else if (is_muldiv) dx_wb_value = md_result;
    else                dx_wb_value = dx_result;
  end

  // ==========================================================================
  // W stage — registered writeback. Breaks the DX self-forward loop: the value
  // written to the regfile (and forwarded to DX) is always a PRIOR instruction.
  // ==========================================================================
  logic [XLEN-1:0] w_pc, w_instr;
  logic            w_valid;

  always_ff @(posedge clk) begin
    if (rst) begin
      w_we    <= 1'b0;
      w_rd    <= 5'd0;
      w_val   <= 32'h0;
      w_valid <= 1'b0;
      w_pc    <= 32'h0;
      w_instr <= 32'h0;
    end else begin
      w_valid <= dx_retire;
      w_pc    <= pc_dx;
      w_instr <= instr_dx;
      w_we    <= dx_retire && rd_we_dx;
      w_rd    <= rd_a;
      w_val   <= dx_wb_value;
    end
  end

  // retire trace reflects the committing W stage
  assign retire_valid  = w_valid;
  assign retire_pc     = w_pc;
  assign retire_instr  = w_instr;
  assign retire_rd_we  = w_we;
  assign retire_rd     = w_rd;
  assign retire_rd_val = w_val;

`ifdef RISCV_FORMAL
  // ==========================================================================
  // RVFI — single-channel retirement, driven from the W stage.
  //
  // The retiring instruction's post-execution state (rs1/rs2 addr+data, next PC,
  // memory access) is computed in DX and latched into the W register alongside
  // the existing retire trace, so every RVFI field describes the SAME committing
  // instruction. 3-SIPP-EN retires ≤1 instruction/cycle, so one channel is exact.
  // ==========================================================================

  // ---- DX-side next-PC of the retiring instruction --------------------------
  // A taken branch/JAL/JALR redirects to redirect_pc; everything else (and a
  // not-taken branch) falls through to pc + ilen. dx_retire already excludes
  // bubbles and multi-cycle stalls, matching the redirect qualification.
  wire [XLEN-1:0] dx_pc_wdata = xfer ? redirect_pc
                                         : (pc_dx + {29'd0, ilen_dx});

  // ---- DX-side memory access of the retiring instruction --------------------
  // Report the aligned word address the core actually drove, plus byte masks.
  // For ordinary (single-beat) accesses this is exact; misaligned 2-beat and
  // AMO accesses report their beat0 view (documented limitation below).
  wire [3:0] dx_ld_rmask = (mem_width == 2'd0) ? (4'b0001 << byte_off) :
                           (mem_width == 2'd1) ? (byte_off[1] ? 4'b1100 : 4'b0011) :
                                                 4'b1111;
  wire       dx_is_ld    = do_load  && !amo_here;
  wire       dx_is_st    = do_store && !amo_here;
  wire [3:0] dx_rmask    = dx_is_ld ? dx_ld_rmask : 4'd0;
  wire [3:0] dx_wmask    = dx_is_st ? be_win[3:0] : 4'd0;

  // ---- W-stage RVFI shadow registers (parallel to the retire trace) ---------
  // order_ctr counts DX retirements; the count assigned to a given retiring
  // instruction is latched into w_order so it travels with it into the W stage
  // (the free-running counter is already one ahead by the time W is reached).
  logic [63:0]     order_ctr;
  logic [63:0]     w_order;
  logic [4:0]      w_rs1_a, w_rs2_a;
  logic [XLEN-1:0] w_rs1v, w_rs2v;
  logic [XLEN-1:0] w_pcw;
  logic [XLEN-1:0] w_memaddr, w_memrdata, w_memwdata;
  logic [3:0]      w_memrmask, w_memwmask;

  always_ff @(posedge clk) begin
    if (rst) begin
      order_ctr <= 64'd0;
      w_order <= 64'd0;
      w_rs1_a <= 5'd0; w_rs2_a <= 5'd0;
      w_rs1v <= 32'h0; w_rs2v <= 32'h0;
      w_pcw <= 32'h0;
      w_memaddr <= 32'h0; w_memrdata <= 32'h0; w_memwdata <= 32'h0;
      w_memrmask <= 4'd0; w_memwmask <= 4'd0;
    end else begin
      if (dx_retire) begin
        w_order   <= order_ctr;
        order_ctr <= order_ctr + 64'd1;
      end
      w_rs1_a    <= rs1_a;
      w_rs2_a    <= rs2_a;
      w_rs1v     <= rs1_val;
      w_rs2v     <= rs2_val;
      w_pcw      <= dx_pc_wdata;
      w_memaddr  <= mem_addr_al;
      w_memrmask <= dx_rmask;
      w_memwmask <= dx_wmask;
      w_memrdata <= dmem_rdata;
      w_memwdata <= dmem_wdata;
    end
  end

  assign rvfi_valid     = w_valid;
  assign rvfi_order     = w_order;
  assign rvfi_insn      = w_instr;
  assign rvfi_trap      = 1'b0;              // 3-SIPP-EN has no exception/trap path
  assign rvfi_halt      = 1'b0;
  assign rvfi_intr      = 1'b0;              // no interrupts
  assign rvfi_mode      = 2'b11;             // machine mode only
  assign rvfi_ixl       = 2'b01;             // XLEN=32
  assign rvfi_rs1_addr  = w_rs1_a;
  assign rvfi_rs2_addr  = w_rs2_a;
  assign rvfi_rs1_rdata = w_rs1v;
  assign rvfi_rs2_rdata = w_rs2v;
  assign rvfi_rd_addr   = w_we ? w_rd  : 5'd0;
  assign rvfi_rd_wdata  = w_we ? w_val : 32'd0;
  assign rvfi_pc_rdata  = w_pc;
  assign rvfi_pc_wdata  = w_pcw;
  assign rvfi_mem_addr  = w_memaddr;
  assign rvfi_mem_rmask = w_memrmask;
  assign rvfi_mem_wmask = w_memwmask;
  assign rvfi_mem_rdata = w_memrdata;
  assign rvfi_mem_wdata = w_memwdata;
`endif

endmodule
