//------------------------------------------------------------------------------
// g9_conv_sva.sv: convolution checkers
//
// g9_conv_ctrl_sva  bound to conv_ctrl
//   C-01  Control and FSM   concurrent + state/arc covers
//         S_IDLE -> S_ROUND1 only on a window handshake, S_ROUND1 -> S_IDLE on
//         the next cycle without a stall, state holds during a stall,
//         in_ready only in S_IDLE.
//
// g9_conv_top_sva   bound to conv_top
//   AX-10 Control and FSM   deferred immediate
//         conv_out_valid is the AND of two separate 4-stage valid pipelines
//         (conv_ctrl, sync reset; conv_engine_16ch, async reset). They must be
//         equal on every cycle out of reset.
//------------------------------------------------------------------------------
`include "g9_sva_defs.svh"

module g9_conv_ctrl_sva (
    input logic clk,
    input logic rst_n,
    input logic state,       // S_IDLE = 0, S_ROUND1 = 1
    input logic in_valid,
    input logic in_ready,
    input logic out_valid,   // conv_ctrl's own out_valid (valid_pipe end)
    input logic out_ready
);
    localparam logic S_IDLE = 1'b0, S_ROUND1 = 1'b1;
    wire stall = out_valid && !out_ready;

    a_ready_only_idle : assert property (@(posedge clk) disable iff (!rst_n)
        in_ready |-> state == S_IDLE)
        else `G9_FAIL("C-01: conv in_ready high outside S_IDLE");

    a_hold_in_stall : assert property (@(posedge clk) disable iff (!rst_n)
        stall |=> $stable(state))
        else `G9_FAIL("C-01: conv state changed during a stall");

    a_idle_to_round1 : assert property (@(posedge clk) disable iff (!rst_n)
        !stall && state == S_IDLE && in_valid |=> state == S_ROUND1)
        else `G9_FAIL("C-01: window accepted in S_IDLE but no move to S_ROUND1");

    a_idle_stays : assert property (@(posedge clk) disable iff (!rst_n)
        !stall && state == S_IDLE && !in_valid |=> state == S_IDLE)
        else `G9_FAIL("C-01: left S_IDLE without a window");

    a_round1_to_idle : assert property (@(posedge clk) disable iff (!rst_n)
        !stall && state == S_ROUND1 |=> state == S_IDLE)
        else `G9_FAIL("C-01: did not return to S_IDLE after round 1");

    // every state and arc (F-FSM-14)
    c_idle             : cover property (@(posedge clk) disable iff (!rst_n) state == S_IDLE);
    c_round1           : cover property (@(posedge clk) disable iff (!rst_n) state == S_ROUND1);
    c_arc_idle_round1  : cover property (@(posedge clk) disable iff (!rst_n) state == S_IDLE ##1 state == S_ROUND1);
    c_arc_round1_idle  : cover property (@(posedge clk) disable iff (!rst_n) state == S_ROUND1 ##1 state == S_IDLE);
    c_arc_idle_idle    : cover property (@(posedge clk) disable iff (!rst_n) state == S_IDLE ##1 state == S_IDLE);
    c_stall_in_idle    : cover property (@(posedge clk) disable iff (!rst_n) stall && state == S_IDLE);
    c_stall_in_round1  : cover property (@(posedge clk) disable iff (!rst_n) stall && state == S_ROUND1);
endmodule : g9_conv_ctrl_sva


module g9_conv_top_sva (
    input logic rst_n,
    input logic ctrl_out_valid,
    input logic engine_out_valid
);
    always_comb begin
        if (rst_n)
            a_valid_pipes_agree : assert final (ctrl_out_valid == engine_out_valid)
                else `G9_FAIL($sformatf("AX-10: conv control valid %0b but engine valid %0b",
                                        ctrl_out_valid, engine_out_valid));
    end
endmodule : g9_conv_top_sva
