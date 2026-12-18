`timescale 1ns / 1ps

// Input : 128-bit packed (16 int8 channels per beat); 2 beats per pixel.
// Output : 128-bit packed; 2 beats per output pixel.
// Input : 26 x 26 x 2 = 1352 total input beats
// Output : 13 x 13 x 2 = 338 total output beats

module maxpool2x2 #(
    parameter int H_IN = 26,
    parameter int W_IN = 26,
    parameter int N_GRP = 2,  // Number of channel groups (2 groups per pixel)
    parameter int LANES = 16,  // Number of channels per group
    parameter int H_OUT = H_IN / 2,
    parameter int W_OUT = W_IN / 2
) (
    input logic clk,
    input logic rst_n,

    input  logic [LANES*8-1:0] in_data,
    input  logic               in_valid,
    output logic               in_ready,

    output logic [LANES*8-1:0] out_data,
    output logic               out_valid,
    input  logic               out_ready,

    output logic img_done
);

  localparam int ROW_W = $clog2(H_IN);
  localparam int COL_W = $clog2(W_IN);
  localparam int GRP_W = $clog2(N_GRP);

  // Internal signals
  logic               beat_valid;
  logic [LANES*8-1:0] beat_data;
  logic [  ROW_W-1:0] beat_row;
  logic [  COL_W-1:0] beat_col;
  logic [  GRP_W-1:0] beat_grp;

  logic               win_valid;
  logic [LANES*8-1:0] win_nw, win_ne, win_sw, win_se;
  logic [  ROW_W-1:0] win_row;
  logic [  COL_W-1:0] win_col;
  logic [  GRP_W-1:0] win_grp;

  logic               emit;
  logic [LANES*8-1:0] max_val;
  logic [  GRP_W-1:0] max_grp;

  logic               downstream_stall;

  mp_input_handler #(
      .H_IN (H_IN),
      .W_IN (W_IN),
      .N_GRP(N_GRP),
      .LANES(LANES)
  ) u_in (
      .clk             (clk),
      .rst_n           (rst_n),
      .in_data         (in_data),
      .in_valid        (in_valid),
      .in_ready        (in_ready),
      .downstream_stall(downstream_stall),
      .beat_valid      (beat_valid),
      .beat_data       (beat_data),
      .beat_row        (beat_row),
      .beat_col        (beat_col),
      .beat_grp        (beat_grp)
  );

  mp_window_gather #(
      .H_IN (H_IN),
      .W_IN (W_IN),
      .N_GRP(N_GRP),
      .LANES(LANES)
  ) u_win (
      .clk       (clk),
      .rst_n     (rst_n),
      .beat_valid(beat_valid),
      .beat_data (beat_data),
      .beat_row  (beat_row),
      .beat_col  (beat_col),
      .beat_grp  (beat_grp),
      .win_valid (win_valid),
      .win_nw    (win_nw),
      .win_ne    (win_ne),
      .win_sw    (win_sw),
      .win_se    (win_se),
      .win_row   (win_row),
      .win_col   (win_col),
      .win_grp   (win_grp)
  );

  mp_max_unit #(
      .H_IN (H_IN),
      .W_IN (W_IN),
      .LANES(LANES),
      .N_GRP(N_GRP)
  ) u_max (
      .win_valid(win_valid),
      .win_nw   (win_nw),
      .win_ne   (win_ne),
      .win_sw   (win_sw),
      .win_se   (win_se),
      .win_row  (win_row),
      .win_col  (win_col),
      .win_grp  (win_grp),
      .max_val  (max_val),
      .max_grp  (max_grp),
      .emit     (emit)
  );

  mp_output_handler #(
      .H_OUT(H_OUT),
      .W_OUT(W_OUT),
      .N_GRP(N_GRP),
      .LANES(LANES)
  ) u_out (
      .clk             (clk),
      .rst_n           (rst_n),
      .emit            (emit),
      .max_val         (max_val),
      .max_grp         (max_grp),
      .out_data        (out_data),
      .out_valid       (out_valid),
      .out_ready       (out_ready),
      .downstream_stall(downstream_stall),
      .img_done        (img_done)
  );

endmodule
