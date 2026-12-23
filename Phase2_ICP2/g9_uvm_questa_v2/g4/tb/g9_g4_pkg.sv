//------------------------------------------------------------------------------
// g9_g4_pkg (grade 4): the whole grade 4 bench in one package.
//
// Grade 3 files are only READ, never changed: the files that need a grade 4
// change are copied into g4/ with a _g4 name (marked [G4] inside). Everything
// else is the grade 3 file itself, found through the include path.
// This package does not import g9_pkg, so the two never clash; class names are
// the same as in grade 3 but live in this package.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
package g9_g4_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // Shared types (grade 3) + the core count the grade 4 bench is sized for
    `include "g9_types.svh"
    localparam int MAX_CORES = 3;   // NUM_ACCEL = 1, 2 or 3

    // Reset agent (grade 3, unchanged)
    `include "reset_item.svh"
    `include "reset_seq.svh"
    `include "reset_config.svh"
    `include "reset_driver.svh"
    `include "reset_monitor.svh"
    `include "reset_agent.svh"

    // Pix agent: passive on each router -> core link; monitor is the G4 copy
    `include "image_item.svh"
    `include "image_seq.svh"
    `include "pix_config.svh"
    `include "pix_driver.svh"
    `include "link_px_item.svh"
    `include "pix_monitor_g4.svh"
    `include "pix_agent.svh"

    // Result agent (grade 3, unchanged), one per core
    `include "ready_item.svh"
    `include "ready_seq.svh"
    `include "result_item.svh"
    `include "result_config.svh"
    `include "result_driver.svh"
    `include "result_monitor.svh"
    `include "result_agent.svh"

    // DMA agent (new)
    `include "dma_item.svh"
    `include "dma_config.svh"
    `include "dma_seq.svh"
    `include "dma_driver.svh"
    `include "dma_monitor.svh"
    `include "dma_agent.svh"

    // Environment: config, env and scoreboard are G4 copies (MAX_CORES);
    // reference model and coverage are the grade 3 files
    `include "g9_env_config_g4.svh"
    `include "g9_ref_model.svh"
    `include "g9_scoreboard_g4.svh"
    `include "g9_coverage.svh"
    `include "g9_env_g4.svh"
    `include "g9_router_model.svh"
    `include "g9_g4_coverage.svh"
    `include "g9_g4_env.svh"

    // Tests: grade 3 base test (reset, drain helpers) + grade 4 tests
    `include "g9_base_test.svh"
    `include "g9_g4_base_test.svh"
    `include "g9_g4_tests.svh"
    `include "g9_g4_cr_test.svh"
endpackage : g9_g4_pkg
