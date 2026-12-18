`timescale 1ns / 1ps

module line_buffer #(
    parameter int IMG_W = 28
) (
    input logic clk,
    input logic rst_n,

    input  logic signed [7:0] in_pixel,
    input  logic              in_valid,
    output logic              in_ready,

    output logic signed [7:0] tap_top,
    output logic signed [7:0] tap_mid,
    output logic signed [7:0] tap_bot,
    output logic              tap_valid,

    output logic [4:0] tap_row,
    output logic [4:0] tap_col,

    input logic tap_ready
);
  localparam int IMG_H = 28;
  logic [4:0] row_q, col_q;
  logic fire;

  logic signed [7:0] linebuf0[0:IMG_W-1];
  logic signed [7:0] linebuf1[0:IMG_W-1];

  assign in_ready = (row_q < 2)? 1'b1 : tap_ready; // allow input until we have at least 2 rows of data
  assign fire = in_valid && in_ready;
  // col_q and row_q update logic
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      row_q <= 0;
      col_q <= 0;
    end else if (fire) begin
      if (col_q == IMG_W - 1) begin
        col_q <= 0;
        if (row_q == IMG_H - 1) begin
          row_q <= 0;
        end else begin
          row_q <= row_q + 1;
        end
      end else begin
        col_q <= col_q + 1;
      end
    end
  end
  // line buffer update logic
  always_ff @(posedge clk) begin
    if (fire) begin
      linebuf0[col_q] <= in_pixel;
      linebuf1[col_q] <= linebuf0[col_q];
    end
  end
  // tap output logic
  assign tap_top   = linebuf1[col_q];
  assign tap_mid   = linebuf0[col_q];
  assign tap_bot   = in_pixel;
  assign tap_row   = row_q;
  assign tap_col   = col_q;
  assign tap_valid = in_valid && (row_q >= 2);

endmodule
