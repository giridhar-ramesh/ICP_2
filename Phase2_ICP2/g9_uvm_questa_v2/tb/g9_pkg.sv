//------------------------------------------------------------------------------
// g9_pkg: every class of the testbench, in dependency order.
// Each step adds its files here.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
package g9_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // Shared types
    `include "g9_types.svh"

    // Reset agent
    `include "reset_item.svh"
    `include "reset_seq.svh"
    `include "reset_config.svh"
    `include "reset_driver.svh"
    `include "reset_monitor.svh"
    `include "reset_agent.svh"

    // Pix agent (pixels into a core)
    `include "image_item.svh"
    `include "image_seq.svh"
    `include "pix_config.svh"
    `include "pix_driver.svh"
    `include "pix_monitor.svh"
    `include "pix_agent.svh"

    // Result agent (fc_out of a core)
    `include "ready_item.svh"
    `include "ready_seq.svh"
    `include "result_item.svh"
    `include "result_config.svh"
    `include "result_driver.svh"
    `include "result_monitor.svh"
    `include "result_agent.svh"

    // Environment
    `include "g9_env_config.svh"
    `include "g9_ref_model.svh"
    `include "g9_scoreboard.svh"
    `include "g9_coverage.svh"
    `include "g9_env.svh"

    // Tests
    `include "g9_base_test.svh"
    `include "g9_tests.svh"
endpackage : g9_pkg
