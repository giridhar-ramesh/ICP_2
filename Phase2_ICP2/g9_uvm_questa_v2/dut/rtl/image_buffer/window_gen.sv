`timescale 1ns / 1ps

module window_generator_3x3 (
    input logic clk,
    input logic rst_n,

    input  logic signed [7:0] tap_top,
    input  logic signed [7:0] tap_mid,
    input  logic signed [7:0] tap_bot,
    input  logic              tap_valid,
    output logic              tap_ready,

    input logic [4:0] tap_row,
    input logic [4:0] tap_col,

    output logic signed [7:0] w00,
    output logic signed [7:0] w01,
    output logic signed [7:0] w02,
    output logic signed [7:0] w10,
    output logic signed [7:0] w11,
    output logic signed [7:0] w12,
    output logic signed [7:0] w20,
    output logic signed [7:0] w21,
    output logic signed [7:0] w22,

    output logic out_valid,
    input  logic out_ready,

    output logic [4:0] win_row,
    output logic [4:0] win_col
);

  logic signed [7:0] top_sr0, top_sr1, top_sr2;
  logic signed [7:0] mid_sr0, mid_sr1, mid_sr2;
  logic signed [7:0] bot_sr0, bot_sr1, bot_sr2;
  logic fire;
  assign tap_ready = (tap_col < 2) ? 1'b1 : out_ready;
  assign fire = tap_valid && tap_ready;
  // shift register logic for each tap
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      top_sr0 <= 0;
      top_sr1 <= 0;
      top_sr2 <= 0;
      mid_sr0 <= 0;
      mid_sr1 <= 0;
      mid_sr2 <= 0;
      bot_sr0 <= 0;
      bot_sr1 <= 0;
      bot_sr2 <= 0;
    end else if (fire) begin
      // shift the registers
      top_sr2 <= top_sr1;
      top_sr1 <= top_sr0;
      top_sr0 <= tap_top;

      mid_sr2 <= mid_sr1;
      mid_sr1 <= mid_sr0;
      mid_sr0 <= tap_mid;

      bot_sr2 <= bot_sr1;
      bot_sr1 <= bot_sr0;
      bot_sr0 <= tap_bot;
    end
  end
  // assign outputs
  assign w00 = top_sr1;
  assign w01 = top_sr0;
  assign w02 = tap_top;
  assign w10 = mid_sr1;
  assign w11 = mid_sr0;
  assign w12 = tap_mid;
  assign w20 = bot_sr1;
  assign w21 = bot_sr0;
  assign w22 = tap_bot;
  assign win_row = tap_row - 2;  // adjust for the 3x3 window
  assign win_col = tap_col - 2;  // adjust for the 3x3 window
  assign out_valid = tap_valid && (tap_col >= 2);  // valid when we have a full 3x3 window



endmodule
