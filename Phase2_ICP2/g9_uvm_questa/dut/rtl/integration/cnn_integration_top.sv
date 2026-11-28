`timescale 1ns / 1ps

import conv_pkg::*;

module cnn_integration_top #(
    parameter int FLATTEN_FIFO_DEPTH = 64,
    parameter int MP_OUT_CNT         = 13 * 13 * 2,
    parameter int MP_OCNT_W          = $clog2(MP_OUT_CNT)
) (
    input logic clk,
    input logic rst_n,

    // External input stream into input_interface.
    input  logic [7:0] s_axis_tdata,
    input  logic       s_axis_tvalid,
    output logic       s_axis_tready,

    // External output stream from fc_layer.
    output logic [127:0] fc_out_data,
    output logic         fc_out_valid,
    input  logic         fc_out_ready,

    // Integration debug signals.
    output logic                 quant_out_valid,
    output logic                 line_tap_valid,
    output logic                 win_out_valid,
    output logic                 conv_out_valid,
    output logic                 conv_out_ready,
    output logic [          4:0] conv_out_row,
    output logic [          4:0] conv_out_col,
    output logic                 conv_out_round,
    output logic                 flat_out_ready,
    output logic                 flat_out_valid,
    output logic [MP_OCNT_W-1:0] flat_beat_idx,
    output logic                 flat_img_done
);

  // input_interface -> quant_adapter
  logic        [7:0] input_pixel_u8;
  logic              input_out_valid;
  logic              input_out_ready;
  logic        [9:0] input_addr;
  logic              input_img_done;

  // quant_adapter -> line_buffer
  logic signed [7:0] quant_pixel_s8;
  logic              quant_out_ready;
  logic        [9:0] quant_addr;
  logic              quant_img_done;

  // line_buffer -> window_generator_3x3
  logic signed [7:0] tap_top;
  logic signed [7:0] tap_mid;
  logic signed [7:0] tap_bot;
  logic              tap_ready;
  logic        [4:0] tap_row;
  logic        [4:0] tap_col;

  // window_generator_3x3 -> window_pack_adapter -> conv_top
  logic signed [7:0] w00, w01, w02;
  logic signed [7:0] w10, w11, w12;
  logic signed [7:0] w20, w21, w22;
  logic               win_out_ready;
  logic       [  4:0] win_row;
  logic       [  4:0] win_col;
  window_t            conv_window;
  logic               conv_in_ready;

  // conv_top -> vec16_pack_adapter -> maxpool_flatten_top
  out_vec16_t         conv_feature_16;
  logic       [127:0] conv_packed_data;
  logic               conv_done;

  // maxpool2x2 -> flatten
  logic       [127:0] mp_out_data;
  logic               mp_out_valid;
  logic               mp_out_ready;
  logic               mp_img_done;

  // flatten -> fullyconnected
  logic       [127:0] flat_out_data;
  logic               flat_frame_start;

  // ---------------- Input interface ----------------
  input_interface u_input_interface (
      .clk          (clk),
      .rst_n        (rst_n),
      .s_axis_tdata (s_axis_tdata),
      .s_axis_tvalid(s_axis_tvalid),
      .s_axis_tready(s_axis_tready),
      .out_pixel_u8 (input_pixel_u8),
      .out_valid    (input_out_valid),
      .out_ready    (input_out_ready),
      .out_addr     (input_addr),
      .img_done     (input_img_done)
  );

  // ---------------- Quant adapter ----------------
  quant_adapter u_quant_adapter (
      .clk         (clk),
      .rst_n       (rst_n),
      .in_pixel_u8 (input_pixel_u8),
      .in_valid    (input_out_valid),
      .in_ready    (input_out_ready),
      .out_pixel_s8(quant_pixel_s8),
      .out_valid   (quant_out_valid),
      .out_ready   (quant_out_ready),
      .in_img_done (input_img_done),
      .in_addr     (input_addr),
      .out_addr    (quant_addr),
      .out_img_done(quant_img_done)
  );

  // ---------------- Image line buffer ----------------
  line_buffer u_line_buffer (
      .clk      (clk),
      .rst_n    (rst_n),
      .in_pixel (quant_pixel_s8),
      .in_valid (quant_out_valid),
      .in_ready (quant_out_ready),
      .tap_top  (tap_top),
      .tap_mid  (tap_mid),
      .tap_bot  (tap_bot),
      .tap_valid(line_tap_valid),
      .tap_row  (tap_row),
      .tap_col  (tap_col),
      .tap_ready(tap_ready)
  );

  // ---------------- 3x3 window generator ----------------
  window_generator_3x3 u_window_generator_3x3 (
      .clk      (clk),
      .rst_n    (rst_n),
      .tap_top  (tap_top),
      .tap_mid  (tap_mid),
      .tap_bot  (tap_bot),
      .tap_valid(line_tap_valid),
      .tap_ready(tap_ready),
      .tap_row  (tap_row),
      .tap_col  (tap_col),
      .w00      (w00),
      .w01      (w01),
      .w02      (w02),
      .w10      (w10),
      .w11      (w11),
      .w12      (w12),
      .w20      (w20),
      .w21      (w21),
      .w22      (w22),
      .out_valid(win_out_valid),
      .out_ready(win_out_ready),
      .win_row  (win_row),
      .win_col  (win_col)
  );

  //   assign win_out_ready = conv_in_ready; // Not needed to assign, use it in module in/outs instead

  // ---------------- Window pack adapter ----------------
  window_pack_adapter u_window_pack_adapter (
      .w00   (w00),
      .w01   (w01),
      .w02   (w02),
      .w10   (w10),
      .w11   (w11),
      .w12   (w12),
      .w20   (w20),
      .w21   (w21),
      .w22   (w22),
      .window(conv_window)
  );

  // ---------------- Convolution top ----------------
  conv_top u_conv_top (
      .clk           (clk),
      .rst_n         (rst_n),
      .in_valid      (win_out_valid),
      .in_ready      (win_out_ready),
      .in_window     (conv_window),
      .in_row        (win_row),
      .in_col        (win_col),
      .out_valid     (conv_out_valid),
      .out_ready     (conv_out_ready),
      .out_feature_16(conv_feature_16),
      .out_row       (conv_out_row),
      .out_col       (conv_out_col),
      .out_round     (conv_out_round),
      .conv_done     (conv_done)
  );

  // ---------------- Conv vector pack adapter ----------------
  vec16_pack_adapter u_vec16_pack_adapter (
      .out_feature_16(conv_feature_16),
      .packed_data   (conv_packed_data)
  );

  // ---------------- MaxPool 2x2 ----------------
  maxpool2x2 u_maxpool (
      .clk      (clk),
      .rst_n    (rst_n),
      .in_data  (conv_packed_data),
      .in_valid (conv_out_valid),
      .in_ready (conv_out_ready),
      .out_data (mp_out_data),
      .out_valid(mp_out_valid),
      .out_ready(mp_out_ready),
      .img_done (mp_img_done)
  );

  // ---------------- Flatten ----------------
  flatten #(
      .FIFO_DEPTH(FLATTEN_FIFO_DEPTH)  // Fifo depth between FC and flatten
  ) u_flatten (
      .clk        (clk),
      .rst_n      (rst_n),
      .in_data    (mp_out_data),
      .in_valid   (mp_out_valid),
      .in_ready   (mp_out_ready),
      .out_data   (flat_out_data),
      .out_valid  (flat_out_valid),
      .out_ready  (flat_out_ready),
      .frame_start(flat_frame_start),
      .img_done   (flat_img_done),
      .beat_idx   (flat_beat_idx)
  );

  // ---------------- Fully connected layer ----------------
  fc_layer u_fc_layer (
      .clk      (clk),
      .rst      (~rst_n),
      .in_data  (flat_out_data),
      .in_valid (flat_out_valid),
      .in_ready (flat_out_ready),
      .out_data (fc_out_data),
      .out_valid(fc_out_valid),
      .out_ready(fc_out_ready)
  );

endmodule
