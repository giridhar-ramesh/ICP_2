`timescale 1ns / 1ps

import conv_pkg::*;

module conv_top #(
    parameter int ENGINE_LAT = 4
) (
    input logic clk,
    input logic rst_n,

    // Input window stream from window generator or testbench
    input  logic    in_valid,
    output logic    in_ready,
    input  window_t in_window,
    input  logic [4:0] in_row,
    input  logic [4:0] in_col,

    // Conv output stream
    output logic             out_valid,
    input  logic             out_ready,       // ready signal from maxpool
    output out_vec16_t       out_feature_16,
    output logic       [4:0] out_row,
    output logic       [4:0] out_col,
    output logic             out_round,

    // One-cycle pulse when the last conv output packet is produced
    output logic conv_done
);

  // ------------------------------------------------------------
  // Internal signals between conv_ctrl, conv_params, and engine
  // ------------------------------------------------------------

  logic                engine_in_valid;
  window_t             engine_window;
  logic                round_sel;

  logic                ctrl_out_valid;
  logic          [4:0] ctrl_out_row;
  logic          [4:0] ctrl_out_col;
  logic                ctrl_out_round;

  logic                engine_out_valid;
  logic                engine_enable;

  kernel_vec16_t       kernels_16;
  bias_vec16_t         biases_16;
  mult_vec16_t         multipliers_16;
  shift_vec16_t        shifts_16;

  // Control block
  // It sends each input window to the engine twice:
  // round_sel = 0 -> output channels 0 to 15
  // round_sel = 1 -> output channels 16 to 31

  conv_ctrl #(
      .ENGINE_LAT(ENGINE_LAT)
  ) u_conv_ctrl (
      .clk  (clk),
      .rst_n(rst_n),

      .in_valid (in_valid),
      .in_ready (in_ready),
      .in_window(in_window),
      .in_row   (in_row),
      .in_col   (in_col),

      .engine_in_valid(engine_in_valid),
      .engine_window  (engine_window),
      .round_sel      (round_sel),
      .engine_enable  (engine_enable),

      .out_valid(ctrl_out_valid),
      .out_ready(out_ready),
      .out_row  (ctrl_out_row),
      .out_col  (ctrl_out_col),
      .out_round(ctrl_out_round)
  );

  // Parameter selector

  conv_params u_conv_params (
      .round_sel(round_sel),

      .kernels_16    (kernels_16),
      .biases_16     (biases_16),
      .multipliers_16(multipliers_16),
      .shifts_16     (shifts_16)
  );

  // 16-channel convolution engine

  conv_engine_16ch u_conv_engine_16ch (
      .clk  (clk),
      .rst_n(rst_n),

      .in_valid(engine_in_valid),
      .in_window(engine_window),
      .enable(engine_enable),

      .kernels_16    (kernels_16),
      .biases_16     (biases_16),
      .multipliers_16(multipliers_16),
      .shifts_16     (shifts_16),

      .out_valid     (engine_out_valid),
      .out_feature_16(out_feature_16)
  );

  // Output metadata

  assign out_valid = engine_out_valid & ctrl_out_valid;

  assign out_row   = ctrl_out_row;
  assign out_col   = ctrl_out_col;
  assign out_round = ctrl_out_round;

  // Done signal
  // Conv output feature map is 26 x 26 x 32.
  // Since each output packet contains 16 channels,
  // the last packet is row 25, col 25, round 1.

  assign conv_done = out_valid && (out_row == 5'd25) && (out_col == 5'd25) && (out_round == 1'b1);

endmodule
