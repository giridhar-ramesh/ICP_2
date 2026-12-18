`timescale 1ns / 1ps


module flatten #(
    parameter int H_OUT      = 13,
    parameter int W_OUT      = 13,
    parameter int N_GRP      = 2,
    parameter int LANES      = 16,
    parameter int FIFO_DEPTH = 32,
    parameter int OUT_CNT    = H_OUT * W_OUT * N_GRP,
    parameter int OCNT_W     = $clog2(OUT_CNT)
) (
    input logic clk,
    input logic rst_n,

    // Upstream (from maxpool)
    input  logic [LANES*8-1:0] in_data,
    input  logic               in_valid,
    output logic               in_ready,

    // Downstream (to FC)
    output logic [LANES*8-1:0] out_data,
    output logic               out_valid,
    input  logic               out_ready,

    // Frame-boundary signals
    output logic              frame_start,
    output logic              img_done,
    output logic [OCNT_W-1:0] beat_idx
);

  localparam int FIFO_CW = $clog2(FIFO_DEPTH + 1);

  // FIX B-02 (Group 9, 18 Dec): flatten needs at least 2 FIFO entries. in_ready
  // is (fifo_count <= FIFO_DEPTH - 2); at depth 1 that is <= -1, the compare is
  // done unsigned, in_ready never drops and words pushed into the full FIFO
  // were silently lost. Stop the build instead of building a broken flatten.
  if (FIFO_DEPTH < 2) begin : g_bad_fifo_depth
    $fatal(1, "flatten: FIFO_DEPTH = %0d, must be 2 or more", FIFO_DEPTH);
  end

  // Internal nets
  logic               fifo_push;
  logic [LANES*8-1:0] fifo_push_data;
  logic               fifo_pop;
  logic [LANES*8-1:0] fifo_pop_data;
  logic               fifo_empty;
  logic               fifo_full;
  logic [FIFO_CW-1:0] fifo_count;

  // Input handler
  flatten_input_handler #(
      .LANES     (LANES),
      .FIFO_DEPTH(FIFO_DEPTH)
  ) u_in_handler (
      .clk           (clk),
      .rst_n         (rst_n),
      .in_data       (in_data),
      .in_valid      (in_valid),
      .in_ready      (in_ready),
      .fifo_push     (fifo_push),
      .fifo_push_data(fifo_push_data),
      .fifo_count    (fifo_count)
  );

  // Rate-matching FIFO
  flatten_fifo #(
      .LANES     (LANES),
      .FIFO_DEPTH(FIFO_DEPTH)
  ) u_fifo (
      .clk      (clk),
      .rst_n    (rst_n),
      .push     (fifo_push),
      .push_data(fifo_push_data),
      .pop      (fifo_pop),
      .pop_data (fifo_pop_data),
      .empty    (fifo_empty),
      .full     (fifo_full),
      .count    (fifo_count)
  );

  // Output handler
  flatten_output_handler #(
      .H_OUT(H_OUT),
      .W_OUT(W_OUT),
      .N_GRP(N_GRP),
      .LANES(LANES)
  ) u_out_handler (
      .clk          (clk),
      .rst_n        (rst_n),
      .fifo_empty   (fifo_empty),
      .fifo_pop_data(fifo_pop_data),
      .fifo_pop     (fifo_pop),
      .out_data     (out_data),
      .out_valid    (out_valid),
      .out_ready    (out_ready),
      .frame_start  (frame_start),
      .img_done     (img_done),
      .beat_idx     (beat_idx)
  );

endmodule
