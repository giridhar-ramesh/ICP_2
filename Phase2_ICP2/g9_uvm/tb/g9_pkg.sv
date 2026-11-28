//------------------------------------------------------------------------------
// g9_pkg: every class of the testbench, in dependency order.
// Each step adds its files here.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
package g9_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // Reset agent
    `include "reset_item.svh"
    `include "reset_seq.svh"
    `include "reset_config.svh"
    `include "reset_driver.svh"
    `include "reset_monitor.svh"
    `include "reset_agent.svh"

    // Environment
    `include "g9_env_config.svh"
    `include "g9_env.svh"

    // Tests
    `include "g9_base_test.svh"
endpackage : g9_pkg
