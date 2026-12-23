`timescale 1ns/1ps
//------------------------------------------------------------------------------
// dma_if (grade 4)
//
// The 32-bit DMA stream into router_input_multi, plus the two side signals the
// bench needs: pkg_size_in (driven as a pin, there is no AXI-Lite in the
// grade 4 DUT) and busy (read only).
// The DMA agent drives tdata/tvalid/tlast/pkg_size; the router drives tready.
//
// L-DMA (grade 4 plan, section 6): rules for the stimulus on this input. They
// judge OUR driver, not the router, so they live here and not in the router
// checker. Group 7's rules for software (F-IR-20, F-IR-22, spec R-11):
//   L-01  tvalid held until the handshake
//   L-02  tdata, tlast and pkg_size_in stable while stalled
//   L-03  tvalid/tready never X out of reset; tdata not X on a valid cycle
//   L-04  pkg_size_in is 1 .. 1024 whenever tvalid is high
//   L-05  pkg_size_in does not change inside a package: every beat of a
//         package (196 x pkg_size beats, counted here) carries the same value
// Tests that break these rules on purpose (pkg_size 0, short packages) clear
// stim_rules_on for those packages; L-03 always applies.
//------------------------------------------------------------------------------
`include "g9_sva_defs.svh"

interface dma_if (input logic clk, input logic rst_n);
    logic [31:0] tdata;
    logic        tvalid;
    logic        tready;
    logic        tlast;
    logic [10:0] pkg_size;   // PKG_SIZE_W = $clog2(1024 + 1) = 11
    logic        busy;

    // Set to 0 by a test while it sends illegal stimulus on purpose
    bit          stim_rules_on = 1'b1;

    clocking drv_cb @(posedge clk);
        default input #1step output #1;
        output tdata, tvalid, tlast, pkg_size;
        input  tready, busy, rst_n;
    endclocking

    clocking mon_cb @(posedge clk);
        default input #1step;
        input tdata, tvalid, tready, tlast, pkg_size, busy, rst_n;
    endclocking

    //--------------------------------------------------------------------------
    // L-DMA checks
    //--------------------------------------------------------------------------
    // Beat counter of the current package, from the handshakes (for L-05)
    int unsigned l_beats;      // beats of the current package so far (0 = none yet)
    int unsigned l_pkg;        // its pkg_size

    always_ff @(posedge clk) begin
        if (!rst_n || !stim_rules_on) begin
            l_beats <= 0;
        end else if (tvalid && tready) begin
            if (l_beats == 0) l_pkg <= pkg_size;
            if (l_beats + 1 == 196 * ((l_beats == 0) ? pkg_size : l_pkg)) l_beats <= 0;
            else                                                         l_beats <= l_beats + 1;
        end
    end

    // L-01
    a_l01_valid_hold : assert property (@(posedge clk) disable iff (!rst_n || !stim_rules_on)
        tvalid && !tready |=> tvalid)
        else `G9_FAIL("L-01 DMA input: tvalid dropped before the handshake");

    // L-02
    a_l02_stable : assert property (@(posedge clk) disable iff (!rst_n || !stim_rules_on)
        tvalid && !tready |=> $stable({tdata, tlast, pkg_size}))
        else `G9_FAIL("L-02 DMA input: tdata, tlast or pkg_size_in changed while stalled");

    // L-03
    a_l03_ctrl_known : assert property (@(posedge clk) disable iff (!rst_n)
        !$isunknown({tvalid, tready}))
        else `G9_FAIL("L-03 DMA input: tvalid or tready is X/Z");
    a_l03_data_known : assert property (@(posedge clk) disable iff (!rst_n)
        tvalid |-> !$isunknown({tdata, tlast, pkg_size}))
        else `G9_FAIL("L-03 DMA input: tdata, tlast or pkg_size_in is X/Z on a valid cycle");

    // L-04
    a_l04_pkg_range : assert property (@(posedge clk) disable iff (!rst_n || !stim_rules_on)
        tvalid |-> pkg_size inside {[1:1024]})
        else `G9_FAIL($sformatf("L-04 DMA input: pkg_size_in %0d outside 1..1024", pkg_size));

    // L-05
    a_l05_pkg_fixed : assert property (@(posedge clk) disable iff (!rst_n || !stim_rules_on)
        tvalid && tready && l_beats != 0 |-> pkg_size == l_pkg)
        else `G9_FAIL($sformatf("L-05 DMA input: pkg_size_in changed to %0d on beat %0d of a package of %0d",
                                pkg_size, l_beats, l_pkg));

    // Covers
    c_l_stall     : cover property (@(posedge clk) disable iff (!rst_n) tvalid && !tready);
    c_l_gap       : cover property (@(posedge clk) disable iff (!rst_n) busy && !tvalid);
    c_l_rules_off : cover property (@(posedge clk) disable iff (!rst_n) !stim_rules_on && tvalid);
endinterface : dma_if
