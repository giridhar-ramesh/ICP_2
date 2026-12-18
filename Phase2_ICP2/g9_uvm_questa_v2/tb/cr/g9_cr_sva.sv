//------------------------------------------------------------------------------
// g9_cr_sva  (constrained-random round 1, 18 Dec)
//
// Cover directives that show backpressure really travelled up the pipeline:
// a stall on one link at the same time as a stall on the link before it.
// If every pair is hit, a stall that starts at fc_out_ready reached
// s_axis_tready. Bound into cnn_integration_top from tb_top_cr.sv.
//
//   stall on a link = valid high and ready low
//   L1 = s_axis (into input_interface)      L2 = input_interface -> quant_adapter
//   L3 = quant_adapter -> line_buffer       L4 = line_buffer -> window_generator
//   L5 = window_generator -> conv_top       L6 = conv_top -> maxpool2x2
//   L7 = maxpool2x2 -> flatten              L8 = flatten -> fc_layer
//   L9 = fc_out (result port)
//
// Covers only, no assertions: nothing here can fail a test.
//------------------------------------------------------------------------------
`timescale 1ns/1ps

module g9_cr_sva (
    input logic clk,
    input logic rst_n,
    input logic l1_valid, l1_ready,
    input logic l2_valid, l2_ready,
    input logic l3_valid, l3_ready,
    input logic l4_valid, l4_ready,
    input logic l5_valid, l5_ready,
    input logic l6_valid, l6_ready,
    input logic l7_valid, l7_ready,
    input logic l8_valid, l8_ready,
    input logic l9_valid, l9_ready
);
    wire s1 = l1_valid && !l1_ready;
    wire s2 = l2_valid && !l2_ready;
    wire s3 = l3_valid && !l3_ready;
    wire s4 = l4_valid && !l4_ready;
    wire s5 = l5_valid && !l5_ready;
    wire s6 = l6_valid && !l6_ready;
    wire s7 = l7_valid && !l7_ready;
    wire s8 = l8_valid && !l8_ready;
    wire s9 = l9_valid && !l9_ready;

    // Neighbouring links stalled in the same cycle
    c_chain_l9_l8 : cover property (@(posedge clk) disable iff (!rst_n) s9 && s8);
    c_chain_l8_l7 : cover property (@(posedge clk) disable iff (!rst_n) s8 && s7);
    c_chain_l7_l6 : cover property (@(posedge clk) disable iff (!rst_n) s7 && s6);
    c_chain_l6_l5 : cover property (@(posedge clk) disable iff (!rst_n) s6 && s5);
    c_chain_l5_l4 : cover property (@(posedge clk) disable iff (!rst_n) s5 && s4);
    c_chain_l4_l3 : cover property (@(posedge clk) disable iff (!rst_n) s4 && s3);
    c_chain_l3_l2 : cover property (@(posedge clk) disable iff (!rst_n) s3 && s2);
    c_chain_l2_l1 : cover property (@(posedge clk) disable iff (!rst_n) s2 && s1);

    // The whole chain: a result waits and the input port stays held for 20
    // cycles in a row. (The core lowers s_axis_tready about every other cycle
    // in normal running, so a single cycle of s1 proves nothing.)
    c_chain_full  : cover property (@(posedge clk) disable iff (!rst_n) (s9 && s1) [*20]);
endmodule : g9_cr_sva
