//------------------------------------------------------------------------------
// g9_lb_sva: line-up check between the pixel address and the line buffer.
// Bound to cnn_integration_top (it compares two of its child blocks).
//
//   L-04  Framing and counters   concurrent
//         On every quant_adapter -> line_buffer handshake, the line buffer's
//         own position (row x 28 + col) equals the address quant_adapter
//         sends with that pixel. The two counters never look at each other.
//------------------------------------------------------------------------------
`include "g9_sva_defs.svh"

module g9_lb_sva #(
    parameter int IMG_W = 28
) (
    input logic       clk,
    input logic       rst_n,
    input logic       quant_out_valid,
    input logic       quant_out_ready,
    input logic [9:0] quant_addr,
    input logic [4:0] tap_row,       // line_buffer row_q
    input logic [4:0] tap_col        // line_buffer col_q
);
    wire fire = quant_out_valid && quant_out_ready;

    a_position_lines_up : assert property (@(posedge clk) disable iff (!rst_n)
        fire |-> (tap_row * IMG_W + tap_col) == quant_addr)
        else `G9_FAIL($sformatf("L-04: line buffer at row %0d col %0d (= %0d) but pixel address is %0d",
                                tap_row, tap_col, tap_row * IMG_W + tap_col, quant_addr));

    c_row_wrap : cover property (@(posedge clk) disable iff (!rst_n) fire && quant_addr == 783);
endmodule : g9_lb_sva
