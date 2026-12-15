//------------------------------------------------------------------------------
// g9_vr_checker: ready/valid rules for one handshake link (AXI-Stream style)
//
// Bound once per internal link of cnn_integration_top (see g9_binds.sv).
// Category: Protocol (AX-01..04) and Reset (AX-05, AX-06).
//
//   AX-01  valid held until the handshake                       concurrent
//   AX-02  payload (data + sideband) stable while stalled       concurrent
//   AX-03  valid and ready never X/Z out of reset               concurrent
//   AX-04  payload never X/Z on a valid cycle                   concurrent
//   AX-05  valid low during reset                               concurrent
//            SYNC_RST = 1: from the 2nd sampled reset cycle (the block
//                          clears on the first clock edge in reset)
//            SYNC_RST = 0: from the 1st sampled reset cycle (async reset,
//                          used for the conv output link)
//   AX-06  valid low on the first clock edge after reset        concurrent
//
//   Covers (CX-01..07): stall, handshake, three handshakes in a row,
//   ready waiting for data, valid rising while ready is low, a stall of
//   50+ cycles, reset hitting a stalled transfer.
//------------------------------------------------------------------------------
`include "g9_sva_defs.svh"

module g9_vr_checker #(
    parameter int    DW       = 8,
    parameter bit    SYNC_RST = 1,
    // 0 for links that can never take three words in a row by design
    // (conv takes a window every 2 cycles, FC a word every 5), so that cover
    // does not stay empty and block coverage closure
    parameter bit    COVER_B2B = 1,
    parameter string NAME     = "link"
) (
    input logic          clk,
    input logic          rst_n,
    input logic          valid,
    input logic          ready,
    input logic [DW-1:0] payload
);

    // ---------------- Protocol ----------------
    // AX-01
    a_valid_hold : assert property (@(posedge clk) disable iff (!rst_n)
        valid && !ready |=> valid)
        else `G9_FAIL($sformatf("%s: valid dropped before the handshake", NAME));

    // AX-02
    a_payload_stable : assert property (@(posedge clk) disable iff (!rst_n)
        valid && !ready |=> $stable(payload))
        else `G9_FAIL($sformatf("%s: payload changed while stalled", NAME));

    // AX-03
    a_ctrl_known : assert property (@(posedge clk) disable iff (!rst_n)
        !$isunknown({valid, ready}))
        else `G9_FAIL($sformatf("%s: valid or ready is X/Z", NAME));

    // AX-04
    a_payload_known : assert property (@(posedge clk) disable iff (!rst_n)
        valid |-> !$isunknown(payload))
        else `G9_FAIL($sformatf("%s: payload has X/Z on a valid cycle", NAME));

    // ---------------- Reset ----------------
    // AX-05
    generate
        if (SYNC_RST) begin : g_sync
            a_no_valid_in_reset : assert property (@(posedge clk)
                !rst_n ##1 !rst_n |-> !valid)
                else `G9_FAIL($sformatf("%s: valid high during reset", NAME));
        end else begin : g_async
            a_no_valid_in_reset : assert property (@(posedge clk)
                !rst_n |-> !valid)
                else `G9_FAIL($sformatf("%s: valid high during reset (async)", NAME));
        end
    endgenerate

    // AX-06
    a_no_valid_at_release : assert property (@(posedge clk)
        $rose(rst_n) |-> !valid)
        else `G9_FAIL($sformatf("%s: valid high on the first cycle after reset", NAME));

    // ---------------- Covers ----------------
    c_stall           : cover property (@(posedge clk) disable iff (!rst_n) valid && !ready);                       // CX-01
    c_handshake       : cover property (@(posedge clk) disable iff (!rst_n) valid && ready);                        // CX-02
    generate if (COVER_B2B) begin : g_b2b
    c_three_in_a_row  : cover property (@(posedge clk) disable iff (!rst_n)
                                        (valid && ready) ##1 (valid && ready) ##1 (valid && ready)); // CX-03
    end endgenerate
    c_ready_waits     : cover property (@(posedge clk) disable iff (!rst_n) ready && !valid);                       // CX-04
    c_valid_first     : cover property (@(posedge clk) disable iff (!rst_n) $rose(valid) && !ready);                // CX-05
    c_long_stall      : cover property (@(posedge clk) disable iff (!rst_n) (valid && !ready) [*50]);               // CX-06
    c_reset_in_stall  : cover property (@(posedge clk) (valid && !ready && rst_n) ##1 !rst_n);                      // CX-07

endmodule : g9_vr_checker
