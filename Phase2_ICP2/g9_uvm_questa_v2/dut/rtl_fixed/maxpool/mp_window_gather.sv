`timescale 1ns / 1ps

// =============================================================================
// mp_window_gather.sv  (16-channel parallel version)
//
// Each beat carries 16 int8 channel values for one (row, col, ch_grp) position.
// We gather the 2x2 spatial window for each of the 16 channels in parallel.
//
// Line buffer:
//   - 128 bits wide (one full beat per entry).
//   - Depth = W_IN * N_GRP = 26 * 2 = 52.
//   - Address = col*N_GRP + ch_grp.
//   - Holds one full row of the previous-row data, indexed by (col, ch_grp).
//
// West-neighbour shift registers:
//   - Indexed by ch_grp (only 2 entries each).
//   - 128 bits wide (16 channels in parallel).
//   - Hold previous column's data per ch_grp.
//
// Two-stage pipeline (same as before):
//   STAGE A: read line buffer (= NORTH 16 channels), register SOUTH and NORTH
//   STAGE B: look up west neighbours, register all four 16-wide vectors
// =============================================================================

module mp_window_gather #(
    parameter int H_IN  = 26,
    parameter int W_IN  = 26,
    parameter int N_GRP = 2,
    parameter int LANES = 16,
    parameter int ROW_W = $clog2(H_IN),
    parameter int COL_W = $clog2(W_IN),
    parameter int GRP_W = $clog2(N_GRP)
) (
    input logic clk,
    input logic rst_n,

    // From input handler
    input logic               beat_valid,
    input logic [LANES*8-1:0] beat_data,
    input logic [  ROW_W-1:0] beat_row,
    input logic [  COL_W-1:0] beat_col,
    input logic [  GRP_W-1:0] beat_grp,

    // To max unit
    output logic               win_valid,
    output logic [LANES*8-1:0] win_nw,
    output logic [LANES*8-1:0] win_ne,
    output logic [LANES*8-1:0] win_sw,
    output logic [LANES*8-1:0] win_se,
    output logic [  ROW_W-1:0] win_row,
    output logic [  COL_W-1:0] win_col,
    output logic [  GRP_W-1:0] win_grp
);

  localparam int LB_DEPTH = W_IN * N_GRP;  // 52
  localparam int LB_AW = $clog2(LB_DEPTH);  // 6

  // ---------------- Line buffer (128b wide) ----------------
  logic [LANES*8-1:0] line_buf[0:LB_DEPTH-1];
  logic [  LB_AW-1:0] lb_addr;
  assign lb_addr = beat_col * N_GRP + beat_grp;

  // ---------------- Stage A ----------------
  logic a_valid;
  logic [LANES*8-1:0] a_south, a_north;
  logic [ROW_W-1:0] a_row;
  logic [COL_W-1:0] a_col;
  logic [GRP_W-1:0] a_grp;

  always_ff @(posedge clk) begin
    if (!rst_n) a_valid <= 1'b0;
    else a_valid <= beat_valid;

    if (beat_valid) begin
      a_south <= beat_data;
      a_north <= line_buf[lb_addr];
      line_buf[lb_addr] <= beat_data;
      a_row <= beat_row;
      a_col <= beat_col;
      a_grp <= beat_grp;
    end
  end

  // ---------------- Stage B ----------------
  logic [LANES*8-1:0] nw_sr   [0:N_GRP-1];
  logic [LANES*8-1:0] sw_sr   [0:N_GRP-1];

  logic               b_valid;
  logic [LANES*8-1:0] b_nw, b_ne, b_sw, b_se;
  logic [ROW_W-1:0] b_row;
  logic [COL_W-1:0] b_col;
  logic [GRP_W-1:0] b_grp;

  always_ff @(posedge clk) begin
    if (!rst_n) b_valid <= 1'b0;
    else b_valid <= a_valid;

    if (a_valid) begin
      b_nw <= nw_sr[a_grp];
      b_ne <= a_north;
      b_sw <= sw_sr[a_grp];
      b_se <= a_south;

      nw_sr[a_grp] <= a_north;
      sw_sr[a_grp] <= a_south;

      b_row <= a_row;
      b_col <= a_col;
      b_grp <= a_grp;
    end
  end

  assign win_valid = b_valid;
  assign win_nw    = b_nw;
  assign win_ne    = b_ne;
  assign win_sw    = b_sw;
  assign win_se    = b_se;
  assign win_row   = b_row;
  assign win_col   = b_col;
  assign win_grp   = b_grp;

endmodule
