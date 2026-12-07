`timescale 1ns/1ps
//------------------------------------------------------------------------------
// pix_if
//
// 8-bit pixel stream into one CNN core (s_axis_tdata/tvalid/tready).
// Grade 3: the pix agent drives data/valid, the core drives ready.
// Grade 4: router -> core link, the pix agent only watches.
//------------------------------------------------------------------------------
interface pix_if (input logic clk, input logic rst_n);
    logic [7:0] data;
    logic       valid;
    logic       ready;

    clocking drv_cb @(posedge clk);
        default input #1step output #1;
        output data, valid;
        input  ready, rst_n;
    endclocking

    clocking mon_cb @(posedge clk);
        default input #1step;
        input data, valid, ready, rst_n;
    endclocking

    // Ready/valid rules: once valid is high it stays high, with the same data,
    // until ready is also high.
    a_valid_hold : assert property (@(posedge clk) disable iff (!rst_n)
        valid && !ready |=> valid)
        else $error("pix_if: valid dropped before ready");
    a_data_stable : assert property (@(posedge clk) disable iff (!rst_n)
        valid && !ready |=> $stable(data))
        else $error("pix_if: data changed while stalled");
    c_stall    : cover property (@(posedge clk) disable iff (!rst_n) valid && !ready);
    c_transfer : cover property (@(posedge clk) disable iff (!rst_n) valid && ready);
endinterface : pix_if
