//------------------------------------------------------------------------------
// g9_mp_sva.sv: max-pool checkers
//
// g9_mp_link_sva  bound to cnn_integration_top
//   M-01  Framing and counters   concurrent
//         On every conv -> max-pool handshake, max-pool's own row, column and
//         group counters equal conv_out_row, conv_out_col and conv_out_round.
//
// g9_mp_sva       bound to maxpool2x2
//   M-04  Bug guard (latent)     deferred immediate + concurrent
//         The output FIFO has no full check on write. It is safe only because
//         max-pool stops taking input at count 6 while 2 words can still be in
//         its 2-stage pipeline. Rule: count + words in flight <= FIFO_DEPTH,
//         and a push never meets a full FIFO.
//------------------------------------------------------------------------------
`include "g9_sva_defs.svh"

module g9_mp_link_sva (
    input logic       clk,
    input logic       rst_n,
    input logic       conv_out_valid,
    input logic       conv_out_ready,
    input logic [4:0] conv_out_row,
    input logic [4:0] conv_out_col,
    input logic       conv_out_round,
    input logic [4:0] mp_row,          // mp_input_handler row_r
    input logic [4:0] mp_col,          // mp_input_handler col_r
    input logic       mp_grp           // mp_input_handler grp_r
);
    wire hs = conv_out_valid && conv_out_ready;

    a_position_lines_up : assert property (@(posedge clk) disable iff (!rst_n)
        hs |-> (mp_row == conv_out_row) && (mp_col == conv_out_col) && (mp_grp == conv_out_round))
        else `G9_FAIL($sformatf("M-01: conv word (%0d,%0d,round %0d) but max-pool counts (%0d,%0d,group %0d)",
                                conv_out_row, conv_out_col, conv_out_round, mp_row, mp_col, mp_grp));

    c_last_word : cover property (@(posedge clk) disable iff (!rst_n)
        hs && conv_out_row == 25 && conv_out_col == 25 && conv_out_round);
endmodule : g9_mp_link_sva


module g9_mp_sva #(
    parameter int FIFO_DEPTH = 8
) (
    input logic       clk,
    input logic       rst_n,
    input logic [3:0] count,       // u_out.count
    input logic       a_valid,     // u_win.a_valid (stage a of the gather pipeline)
    input logic       b_valid,     // u_win.b_valid = win_valid (stage b)
    input logic       emit         // push into the output FIFO
);
    // M-04 (deferred immediate): room for everything already in flight
    always_comb begin
        if (rst_n)
            a_fifo_room : assert final (count + a_valid + b_valid <= FIFO_DEPTH)
                else `G9_FAIL($sformatf("M-04: max-pool FIFO count %0d + %0d words in flight > %0d",
                                        count, a_valid + b_valid, FIFO_DEPTH));
    end

    // M-04 (concurrent): a push never meets a full FIFO
    a_no_push_full : assert property (@(posedge clk) disable iff (!rst_n)
        emit |-> count < FIFO_DEPTH)
        else `G9_FAIL("M-04: max-pool pushed into a full output FIFO");

    c_stall_level : cover property (@(posedge clk) disable iff (!rst_n) count == FIFO_DEPTH - 2);
    c_fullest     : cover property (@(posedge clk) disable iff (!rst_n) count + a_valid + b_valid == FIFO_DEPTH);
endmodule : g9_mp_sva
