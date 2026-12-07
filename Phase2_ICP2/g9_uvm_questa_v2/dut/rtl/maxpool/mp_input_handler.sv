`timescale 1ns / 1ps

// Accepts 128-bit beats: each beat = 16 signed int8 channel values.
// One pixel = 2 beats (channels 0..15 then channels 16..31).
// Position counters: (row, col, ch_grp) where ch_grp = 0 or 1.
// Beats per frame = 26 * 26 * 2 = 1352.

module mp_input_handler #(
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

    // Input from conv
    input  logic [LANES*8-1:0] in_data,
    input  logic               in_valid,
    output logic               in_ready,

    // Back-pressure from output stage
    input logic downstream_stall,

    // To window_gather
    output logic               beat_valid,
    output logic [LANES*8-1:0] beat_data,
    output logic [  ROW_W-1:0] beat_row,
    output logic [  COL_W-1:0] beat_col,
    output logic [  GRP_W-1:0] beat_grp
);

  logic [ROW_W-1:0] row_r;
  logic [COL_W-1:0] col_r;
  logic [GRP_W-1:0] grp_r;

  logic accept;
  assign in_ready = !downstream_stall;
  assign accept   = in_valid && in_ready;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      row_r <= '0;
      col_r <= '0;
      grp_r <= '0;
    end else if (accept) begin
      if (grp_r == N_GRP - 1) begin  // if not group 2:
        grp_r <= '0;
        if (col_r == W_IN - 1) begin
          col_r <= '0;
          row_r <= (row_r == H_IN - 1) ? '0 : row_r + 1'b1;
        end else begin
          col_r <= col_r + 1'b1;
        end
      end else begin
        grp_r <= grp_r + 1'b1;
      end
    end
  end

  assign beat_valid = accept;
  assign beat_data  = in_data;
  assign beat_row   = row_r;
  assign beat_col   = col_r;
  assign beat_grp   = grp_r;

endmodule
