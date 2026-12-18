//------------------------------------------------------------------------------
// g9_cr_pkg  (constrained-random round 1, 18 Dec)
//
// The random-stimulus classes, in their own package so that g9_pkg and every
// existing test stay exactly as they are. Compiled by run_cr.do after
// g9_pkg_v2.sv; tb_top_cr imports it so the factory sees g9_cr_test.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
package g9_cr_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import g9_pkg::*;

    `include "g9_cr_knobs.svh"
    `include "pix_driver_cr.svh"
    `include "g9_cr_seqs.svh"
    `include "g9_cr_coverage.svh"
    `include "g9_cr_test.svh"
endpackage : g9_cr_pkg
