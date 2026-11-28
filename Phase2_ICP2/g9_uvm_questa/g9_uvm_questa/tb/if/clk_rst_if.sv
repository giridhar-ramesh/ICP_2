`timescale 1ns/1ps
//------------------------------------------------------------------------------
// clk_rst_if
//
// Clock and active-low reset. tb_top toggles clk; the reset agent drives rst_n.
// Clocking blocks: drivers write #1 after the edge, monitors sample just
// before it (#1step), so TB and DUT never race on the same edge.
//------------------------------------------------------------------------------
interface clk_rst_if;
    logic clk;
    logic rst_n;

    clocking drv_cb @(posedge clk);
        default output #1;
        output rst_n;
    endclocking

    clocking mon_cb @(posedge clk);
        default input #1step;
        input rst_n;
    endclocking
endinterface : clk_rst_if
