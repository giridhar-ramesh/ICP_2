`timescale 1ns/1ps
//------------------------------------------------------------------------------
// result_if
//
// fc_out port of one CNN core: 128-bit word holding ten int8 scores.
// The core drives data/valid, the result agent drives ready.
//------------------------------------------------------------------------------
interface result_if (input logic clk, input logic rst_n);
    logic [127:0] data;
    logic         valid;
    logic         ready;

    clocking drv_cb @(posedge clk);
        default input #1step output #1;
        output ready;
        input  valid, rst_n;
    endclocking

    clocking mon_cb @(posedge clk);
        default input #1step;
        input data, valid, ready, rst_n;
    endclocking

    a_valid_hold : assert property (@(posedge clk) disable iff (!rst_n)
        valid && !ready |=> valid)
        else $error("result_if: fc_out_valid dropped before fc_out_ready");
    a_data_stable : assert property (@(posedge clk) disable iff (!rst_n)
        valid && !ready |=> $stable(data))
        else $error("result_if: fc_out_data changed while stalled");
    // F-X-01: no result is offered while reset is active, nor on the first
    // clock edge after it is released. Group 7 use a synchronous reset, so
    // fc_out_valid is cleared AT the first edge with rst_n low: check from the
    // edge after that (|=>), not the same edge.
    a_no_valid_in_reset : assert property (@(posedge clk)
        !rst_n |=> (valid !== 1'b1))
        else $error("result_if: fc_out_valid high during reset");
    a_no_valid_after_reset : assert property (@(posedge clk)
        $rose(rst_n) |-> (valid !== 1'b1))
        else $error("result_if: fc_out_valid high right after reset release");
    c_stall    : cover property (@(posedge clk) disable iff (!rst_n) valid && !ready);
    // a result held for 100+ cycles by backpressure (F-CO-09)
    c_long_stall : cover property (@(posedge clk) disable iff (!rst_n)
        (valid && !ready) [*100]);
    c_transfer : cover property (@(posedge clk) disable iff (!rst_n) valid && ready);
endinterface : result_if
