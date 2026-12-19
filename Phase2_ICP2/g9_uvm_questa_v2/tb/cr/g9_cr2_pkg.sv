//------------------------------------------------------------------------------
// g9_cr2_pkg  (constrained-random round 2, 19 Dec)
//
// Round 2 classes on top of round 1 (g9_cr_pkg is not changed).
// Compiled by run_cr2.do / regression_cr2.do; tb_top_cr2 imports it.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
package g9_cr2_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import g9_pkg::*;
    import g9_cr_pkg::*;

    `include "g9_cr2_knobs.svh"
    `include "pix_driver_cr2.svh"
    `include "g9_cr2_coverage.svh"
    `include "g9_cr2_test.svh"
endpackage : g9_cr2_pkg
