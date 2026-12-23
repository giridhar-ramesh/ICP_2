# Grade 4 bug injection

Each folder holds a broken copy of `dut/rtl_fixed/router/router_input_multi.sv`
with one deliberate bug (marked `MUTANT` in the code). The bench must FAIL on
every one of them; if it passes, a checker is missing.

| Bug | What is broken | Test | Caught by (Verilator, 23 Dec) |
|---|---|---|---|
| m1_byte_swap | bytes of each DMA beat sent in reverse order (byte 3 first) | g9_g4_smoke_test | R-14 byte order, first byte; router model, scoreboard |
| m2_start_core1 | every package starts on core 1 instead of core 0 | g9_g4_round_robin_test | R-13 round robin, first byte; router model |
| m3_end_on_tlast | package ends when tlast comes, not after pkg_size images | g9_g4_tlast_test | R-11 package bytes (idle after 2 images + 776 bytes of 3) |
| m4_drop_byte | one byte per package is skipped (byte 2 of beat 10, image 0) | g9_g4_byte_order_test | R-09 beat spacing; router model, scoreboard |

Run one: `do g4/run_g4.do g9_g4_smoke_test 1 2 {} m1_byte_swap`
Run all four: `do g4/run_bugs_g4.do` -> results/bugs_g4_<stamp>/summary.txt
(every line must say CAUGHT).
