`timescale 1ns / 1ps

import conv_pkg::*;

module window_pack_adapter (
    input logic signed [7:0] w00,
    input logic signed [7:0] w01,
    input logic signed [7:0] w02,
    input logic signed [7:0] w10,
    input logic signed [7:0] w11,
    input logic signed [7:0] w12,
    input logic signed [7:0] w20,
    input logic signed [7:0] w21,
    input logic signed [7:0] w22,

    output window_t window
);

  // Row-major 3x3 tap order expected by conv_top/conv_engine.
  assign window[0] = w00;
  assign window[1] = w01;
  assign window[2] = w02;
  assign window[3] = w10;
  assign window[4] = w11;
  assign window[5] = w12;
  assign window[6] = w20;
  assign window[7] = w21;
  assign window[8] = w22;

endmodule
