//------------------------------------------------------------------------------
// g9_sva_defs.svh: shared macros for the Group 9 assertion checkers
//
// G9_FAIL(msg)     normal assertion failure: $error, so regression_v3.do
//                  counts it as an SVA failure and the run FAILS.
// G9_KB_FAIL(msg)  failure of a known-bug (kb_) assertion. With +G9_KB_SVA
//                  on the vsim line (run_v3.do / regression_v3.do in kb mode)
//                  it prints a warning tagged [G9_SVA_KB], which the
//                  regression counts in its own column. Without the plusarg it
//                  is a normal $error.
//
// Every checker that uses G9_KB_FAIL declares:   bit kb_mode;
//                                                initial kb_mode = $test$plusargs("G9_KB_SVA");
//------------------------------------------------------------------------------
`ifndef G9_SVA_DEFS_SVH
`define G9_SVA_DEFS_SVH

`define G9_FAIL(msg) $error("[G9_SVA] %s", msg)

`define G9_KB_FAIL(msg) \
    if (kb_mode) $warning("[G9_SVA_KB] KNOWN BUG: %s", msg); \
    else         $error("[G9_SVA] %s (known bug, run with +G9_KB_SVA to report it as known)", msg)

`endif
