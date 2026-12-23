//------------------------------------------------------------------------------
// g9_fc_sva.sv: fully connected layer checkers
//
// g9_fc_sva       bound to fc_layer (Group 7's fullyconnected.sv)
//   FC-01  Control and FSM   concurrent (moves) + deferred immediate (ready/valid)
//          Only IDLE -> WAIT_INPUT -> COMPUTE -> WAIT_INPUT or DONE -> IDLE.
//          COMPUTE lasts exactly 4 cycles per word. in_ready is high exactly
//          in WAIT_INPUT; out_valid only in DONE.
//   K-01c  Bug guard (kb)    immediate, in a clocked always block
//          At the result snapshot every class accumulator must equal its bias
//          plus the sum of (input + 128) x weight over the 338 words FC took
//          in this image. The checker adds this up itself as the words arrive.
//          Expected to fail on an image that follows another image with no
//          reset in between (stale product, F-FC-07).
//
// g9_fc_link_sva  bound to cnn_integration_top
//   F-05   Framing and counters   concurrent
//          flat_beat_idx equals fc_layer's chunk_count on every word handshake.
//------------------------------------------------------------------------------
`include "g9_sva_defs.svh"

module g9_fc_sva #(
    parameter int INPUT_SIZE  = 5408,
    parameter int OUTPUT_SIZE = 10
) (
    input logic               clk,
    input logic               rst,          // fc_layer's reset, active high (= ~rst_n)
    input logic [1:0]         state,        // IDLE=0 WAIT_INPUT=1 COMPUTE=2 DONE=3
    input logic               in_valid,
    input logic               in_ready,
    input logic [127:0]       in_data,
    input logic               out_valid,
    input logic               out_ready,
    input int                 chunk_count,
    input logic [1:0]         drain_count,
    input logic signed [31:0] acc  [0:OUTPUT_SIZE-1],
    input logic signed [31:0] bias [0:OUTPUT_SIZE-1],
    input logic [31:0]        weights_0 [INPUT_SIZE/4],
    input logic [31:0]        weights_1 [INPUT_SIZE/4],
    input logic [31:0]        weights_2 [INPUT_SIZE/4],
    input logic [31:0]        weights_3 [INPUT_SIZE/4],
    input logic [31:0]        weights_4 [INPUT_SIZE/4],
    input logic [31:0]        weights_5 [INPUT_SIZE/4],
    input logic [31:0]        weights_6 [INPUT_SIZE/4],
    input logic [31:0]        weights_7 [INPUT_SIZE/4],
    input logic [31:0]        weights_8 [INPUT_SIZE/4],
    input logic [31:0]        weights_9 [INPUT_SIZE/4]
);
    localparam logic [1:0] IDLE = 2'd0, WAIT_INPUT = 2'd1, COMPUTE = 2'd2, DONE = 2'd3;

    bit kb_mode;
    initial kb_mode = $test$plusargs("G9_KB_SVA");

    //--------------------------------------------------------------------------
    // FC-01: state moves
    //--------------------------------------------------------------------------
    a_idle_moves : assert property (@(posedge clk) disable iff (rst)
        state == IDLE |=> (state == IDLE || state == WAIT_INPUT))
        else `G9_FAIL("FC-01: illegal move out of IDLE");

    a_idle_needs_valid : assert property (@(posedge clk) disable iff (rst)
        state == IDLE && !in_valid |=> state == IDLE)
        else `G9_FAIL("FC-01: left IDLE without in_valid");

    a_wait_moves : assert property (@(posedge clk) disable iff (rst)
        state == WAIT_INPUT |=> (state == WAIT_INPUT || state == COMPUTE))
        else `G9_FAIL("FC-01: illegal move out of WAIT_INPUT");

    a_compute_4_cycles : assert property (@(posedge clk) disable iff (rst)
        state == WAIT_INPUT && in_valid |=> (state == COMPUTE) [*4] ##1 (state != COMPUTE))
        else `G9_FAIL("FC-01: COMPUTE did not last exactly 4 cycles");

    a_compute_moves : assert property (@(posedge clk) disable iff (rst)
        state == COMPUTE |=> (state == COMPUTE || state == WAIT_INPUT || state == DONE))
        else `G9_FAIL("FC-01: illegal move out of COMPUTE");

    a_done_holds : assert property (@(posedge clk) disable iff (rst)
        state == DONE && !(out_valid && out_ready) |=> state == DONE)
        else `G9_FAIL("FC-01: left DONE before the result handshake");

    a_done_moves : assert property (@(posedge clk) disable iff (rst)
        state == DONE |=> (state == DONE || state == IDLE))
        else `G9_FAIL("FC-01: illegal move out of DONE");

    //--------------------------------------------------------------------------
    // FC-01: ready and valid against the state (deferred immediate)
    //--------------------------------------------------------------------------
    always_comb begin
        if (!rst) begin
            a_ready_in_wait : assert final (in_ready == (state == WAIT_INPUT))
                else `G9_FAIL("FC-01: in_ready does not match WAIT_INPUT");
            a_valid_in_done : assert final (!out_valid || state == DONE)
                else `G9_FAIL("FC-01: out_valid high outside DONE");
        end
    end

    //--------------------------------------------------------------------------
    // K-01c: accumulator check (immediate, in a clocked block)
    //--------------------------------------------------------------------------
    longint exp_acc [OUTPUT_SIZE];
    int unsigned img_no;

    function automatic longint fc_weight(int n, int i);
        logic [31:0] w;
        case (n)
            0: w = weights_0[i >> 2];  1: w = weights_1[i >> 2];
            2: w = weights_2[i >> 2];  3: w = weights_3[i >> 2];
            4: w = weights_4[i >> 2];  5: w = weights_5[i >> 2];
            6: w = weights_6[i >> 2];  7: w = weights_7[i >> 2];
            8: w = weights_8[i >> 2];  default: w = weights_9[i >> 2];
        endcase
        return longint'($signed(w[(i % 4) * 8 +: 8]));
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            img_no = 0;
        end else begin
            // image starts: FC loads the biases
            if (state == IDLE && in_valid)
                for (int n = 0; n < OUTPUT_SIZE; n++) exp_acc[n] = bias[n];
            // a word is taken: add its 16 inputs
            if (state == WAIT_INPUT && in_valid) begin
                for (int b = 0; b < 16; b++) begin
                    automatic int     i = chunk_count * 16 + b;
                    automatic longint x = longint'($signed(in_data[b*8 +: 8])) + 128;
                    for (int n = 0; n < OUTPUT_SIZE; n++) exp_acc[n] += x * fc_weight(n, i);
                end
            end
            // result snapshot: the cycle FC turns acc into out_data
            if (state == DONE && drain_count == 2 && !out_valid) begin
                img_no++;
                for (int n = 0; n < OUTPUT_SIZE; n++) begin
                    kb_fc_acc_exact : assert (longint'(acc[n]) == exp_acc[n])
                        else `G9_KB_FAIL($sformatf("K-01c: FC image %0d class %0d accumulator %0d, expected %0d (diff %0d)",
                                                   img_no, n, acc[n], exp_acc[n], longint'(acc[n]) - exp_acc[n]));
                end
            end
        end
    end

    //--------------------------------------------------------------------------
    // Covers: every state and arc (F-FSM-14), long wait for input (F-FSM-15)
    //--------------------------------------------------------------------------
    c_idle            : cover property (@(posedge clk) disable iff (rst) state == IDLE);
    c_wait            : cover property (@(posedge clk) disable iff (rst) state == WAIT_INPUT);
    c_compute         : cover property (@(posedge clk) disable iff (rst) state == COMPUTE);
    c_done            : cover property (@(posedge clk) disable iff (rst) state == DONE);
    c_arc_idle_wait   : cover property (@(posedge clk) disable iff (rst) state == IDLE       ##1 state == WAIT_INPUT);
    c_arc_wait_comp   : cover property (@(posedge clk) disable iff (rst) state == WAIT_INPUT ##1 state == COMPUTE);
    c_arc_comp_wait   : cover property (@(posedge clk) disable iff (rst) state == COMPUTE    ##1 state == WAIT_INPUT);
    c_arc_comp_done   : cover property (@(posedge clk) disable iff (rst) state == COMPUTE    ##1 state == DONE);
    c_arc_done_idle   : cover property (@(posedge clk) disable iff (rst) state == DONE       ##1 state == IDLE);
    c_done_waits      : cover property (@(posedge clk) disable iff (rst) state == DONE && out_valid && !out_ready);
    c_long_wait_input : cover property (@(posedge clk) disable iff (rst) (state == WAIT_INPUT && !in_valid) [*100]);
endmodule : g9_fc_sva


module g9_fc_link_sva (
    input logic       clk,
    input logic       rst_n,
    input logic       flat_out_valid,
    input logic       flat_out_ready,
    input logic [8:0] flat_beat_idx,
    input int         chunk_count
);
    wire hs = flat_out_valid && flat_out_ready;

    a_word_count_lines_up : assert property (@(posedge clk) disable iff (!rst_n)
        hs |-> int'(flat_beat_idx) == chunk_count)
        else `G9_FAIL($sformatf("F-05: flatten beat %0d but FC is on word %0d", flat_beat_idx, chunk_count));

    c_last_word : cover property (@(posedge clk) disable iff (!rst_n) hs && flat_beat_idx == 337);
endmodule : g9_fc_link_sva
