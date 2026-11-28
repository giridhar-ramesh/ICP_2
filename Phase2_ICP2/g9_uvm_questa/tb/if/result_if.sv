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
    c_stall    : cover property (@(posedge clk) disable iff (!rst_n) valid && !ready);
    c_transfer : cover property (@(posedge clk) disable iff (!rst_n) valid && ready);
endinterface : result_if
