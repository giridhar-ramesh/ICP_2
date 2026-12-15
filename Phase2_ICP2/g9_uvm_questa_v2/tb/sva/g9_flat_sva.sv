//------------------------------------------------------------------------------
// g9_flat_sva: flatten FIFO checker, bound to flatten_fifo
//
//   K-02a  Bug guard (kb)   concurrent
//          The FIFO is never pushed while full. flatten_fifo only writes on
//          push AND NOT full, so a push on full is dropped without a trace.
//          Expected to fail at FLATTEN_FIFO_DEPTH = 1 (F-FL-05).
//------------------------------------------------------------------------------
`include "g9_sva_defs.svh"

module g9_flat_sva #(
    parameter int FIFO_DEPTH = 32,
    parameter int CW         = 6
) (
    input logic          clk,
    input logic          rst_n,
    input logic          push,
    input logic          pop,
    input logic          full,
    input logic          empty,
    input logic [CW-1:0] count
);
    bit kb_mode;
    initial kb_mode = $test$plusargs("G9_KB_SVA");

    kb_flat_push_full : assert property (@(posedge clk) disable iff (!rst_n)
        push |-> !full)
        else `G9_KB_FAIL($sformatf("K-02a: flatten FIFO pushed while full (FIFO_DEPTH = %0d), word lost", FIFO_DEPTH));

    a_no_pop_empty : assert property (@(posedge clk) disable iff (!rst_n)
        pop |-> !empty)
        else `G9_FAIL("flatten FIFO popped while empty");

    c_fullest_legal : cover property (@(posedge clk) disable iff (!rst_n) count == FIFO_DEPTH - 1);
    c_push_and_pop  : cover property (@(posedge clk) disable iff (!rst_n) push && pop);
endmodule : g9_flat_sva
