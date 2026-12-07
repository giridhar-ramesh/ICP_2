`timescale 1ns / 1ps

// 16 parallel max-of-4 units, one per channel lane.
// emits when win_valid AND row odd AND col odd  (south-east corner of a 2x2 window when a row is done).
// Channel group passes through unchanged.

module mp_max_unit #(
    parameter int H_IN  = 26,
    parameter int W_IN  = 26,
    parameter int LANES = 16,
    parameter int N_GRP = 2,
    parameter int ROW_W = $clog2(H_IN),
    parameter int COL_W = $clog2(W_IN),
    parameter int GRP_W = $clog2(N_GRP)
) (
    input logic               win_valid,
    input logic [LANES*8-1:0] win_nw,
    input logic [LANES*8-1:0] win_ne,
    input logic [LANES*8-1:0] win_sw,
    input logic [LANES*8-1:0] win_se,
    input logic [  ROW_W-1:0] win_row,
    input logic [  COL_W-1:0] win_col,
    input logic [  GRP_W-1:0] win_grp,

    output logic [LANES*8-1:0] max_val,
    output logic [  GRP_W-1:0] max_grp,
    output logic               emit
);

  // 16 independent max-of-4 lanes, all combinational
  genvar i;
  generate
    for (i = 0; i < LANES; i = i + 1) begin : lane
      logic signed [7:0] nw, ne, sw, se;
      logic signed [7:0] mn, ms, mall;

      assign nw = win_nw[i*8+:8];
      assign ne = win_ne[i*8+:8];
      assign sw = win_sw[i*8+:8];
      assign se = win_se[i*8+:8];

      assign mn = (nw > ne) ? nw : ne;
      assign ms = (sw > se) ? sw : se;
      assign mall = (mn > ms) ? mn : ms;

      assign max_val[i*8+:8] = mall;
    end
  endgenerate

  assign max_grp = win_grp;
  assign emit    = win_valid && win_row[0] && win_col[0];

endmodule
