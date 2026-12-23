# Grade 4 bench (router_input_multi + NUM_ACCEL cores)

Steps 1 and 2 of the grade 4 plan, plus the back-to-back packages test.
DUT: fixed RTL (`dut/rtl_fixed`), FLATTEN_FIFO_DEPTH 512, known-bug mode off.

Everything for grade 4 is in this folder. **No grade 3 file is changed**: the grade 3
files the bench reuses (agents, reference model, coverage, base test, core checkers,
interfaces) are only read through the include path. The four that need a grade 4
change are copied here with a `_g4` name. The grade 4 bench is its own package
(`g9_g4_pkg`, does not import `g9_pkg`) and its own bind module (`g9_binds_g4`), so
every grade 3 script runs exactly as before.

## Run (QuestaSim), from the bench folder

    cd H:/Downloads/ICP2_V3/ICP_2/Phase2_ICP2/g9_uvm_questa_v2
    do g4/run_g4.do g9_g4_smoke_test
    do g4/run_g4.do g9_g4_round_robin_test 1        <- seed 1
    do g4/run_g4.do g9_g4_round_robin_test 1 3      <- NUM_ACCEL = 3 build (F-IR-18)

## Tests

| Test | What it does | Features |
|---|---|---|
| g9_g4_smoke_test | pkg_size 1, MNIST 6: reaches core 0 only, golden scores, latency 391/392 | F-IR-01, 02, 03, 06 |
| g9_g4_byte_order_test | images whose pixel value encodes its position or byte lane; pkg 1 then pkg 3 | F-IR-02, 03 |
| g9_g4_round_robin_test | pkg_size 2, 3, 5 after idle: images alternate cores, every package starts on core 0 | F-IR-07, 13, 15 |
| g9_g4_packages_test | sizes 1, 2, 3, 3, 1 back to back, no DMA gap between packages | F-IR-08, 11, 14 |
| g9_g4_core_stall_test | core 1's fc_out_ready low for 20000 cycles during a 6-image package: router must stall inside core 1's third image, never skip to core 0, then finish correctly | F-IR-05, 16 |
| g9_g4_reset_test | reset mid-beat, at an image boundary, mid-package, and with a result waiting; each followed by a clean package that must start on core 0, no stray pixels, exact results | F-IR-21 |
| g9_g4_dma_gaps_test | 6 packages with random DMA gaps (up to 50 cycles, or one before every beat), the last two back to back: no byte lost, busy stays high through gaps | F-IR-04 |
| g9_g4_tlast_test | tlast one beat early, random, missing, normal; packages still end by beat count (busy falls only after 784 x pkg_size bytes) | F-IR-09 |
| g9_g4_busy_test | busy low when idle, rises with the first beat, falls 1 cycle after the last byte (while the cores still compute), 1-cycle dip between back-to-back packages | F-IR-19 |
| g9_g4_short_package_test | fewer beats than pkg_size: router waits forever (busy, tready high); reset clears it; a new package sent instead is swallowed as the missing image (finding) | F-IR-22 |
| g9_g4_pkg_zero_test | pkg_size 0 with tvalid high (1 and 3 images offered): router stays idle, takes no beat; driver times out after 500 cycles; then a normal package works | F-IR-12 |
| g9_g4_big_package_test | one package of 1024 images (pool of 16, Python run once per pool image): split 512 / 512, busy high for all 802,816 bytes, all exact. Long in Questa; quick run: `do g4/run_g4.do g9_g4_big_package_test random 2 +G9_BIG_PKG=64` | F-IR-12 |

## Files

| File | What |
|---|---|
| `run_g4.do` | compile + run one grade 4 test, results/g4_<test>_n<N>_s<seed>_<time>/ |
| `tb/g9_g4_pkg.sv` | package g9_g4_pkg: lists every file the grade 4 bench compiles |
| `tb/g9_g4_dut.sv` | our wrapper: router_input_multi + NUM_ACCEL cores, packed per-core ports |
| `tb/tb_top_g4.sv` | top, `-GNUM_ACCEL`, `-GFLATTEN_DEPTH` |
| `tb/g9_router_model.svh` | router model: beat counting, byte order, round robin, pixel-by-pixel check, package split check, reset |
| `tb/g9_g4_env.svh` | g9_g4_env_config / g9_g4_env (adds DMA agent + router model) |
| `tb/g9_g4_base_test.svh` | build for grade 4, `send_package`, `send_pkg`, `set_core_ready`, `wait_router_idle` |
| `tb/g9_g4_tests.svh` | the four tests above |
| `if/dma_if.sv` | 32-bit DMA stream + pkg_size_in + busy |
| `agents/dma_agent/` | item = one package; driver (beat gaps, tlast modes, timeout), monitor (beats + PKG_START on the cycle the router leaves IDLE) |
| `agents/pix_agent/link_px_item.svh` | one pixel on a router-to-core link |

Grade 4 copies of grade 3 files (diff against the original to see the change):

| Copy | Original | Change |
|---|---|---|
| `agents/pix_agent/pix_monitor_g4.svh` | `tb/agents/pix_agent/pix_monitor.svh` | extra per-pixel port `ap_px` |
| `env/g9_env_config_g4.svh` | `tb/env/g9_env_config.svh` | arrays `[MAX_CORES]` instead of `[2]` |
| `env/g9_env_g4.svh` | `tb/env/g9_env.svh` | same, plus core 2 connections |
| `env/g9_scoreboard_g4.svh` | `tb/env/g9_scoreboard.svh` | same, plus core 2 imports |
| `sva/g9_binds_g4.sv` | `tb/sva/g9_binds.sv` | module g9_binds_g4; A-CO-05 limit 3000 above depth 128 (grade 3 open item 1; longest wait measured 2632 at 512) |

`MAX_CORES = 3` is defined in `g9_g4_pkg`.

## Not done yet (plan steps 3 to 8)

Directed tests dma_gaps, tlast, busy, short_package, pkg_zero, big_package;
router assertions R-01..R-10 + L-DMA; bug injection; g9_g4_coverage and one g9_coverage per
core; random test; regression_g4.do.

## Questa status (22 Dec 2026, QuestaSim 2022.1)

All four tests pass at NUM_ACCEL 2, round robin also at 3: 0 UVM errors, 0 routing
mismatches, every result exact, no [G9_SVA] failures. Known warnings, all harmless:
- vlog-13314 (port kind defaults to var): Group 7 RTL and checker files, same as grade 3
- vsim-3015 PCDPC on flat_fifo_count: grade 3 bind widens a 10-bit count, same as grade 3
- vsim-3838 (i_pix_if valid/data written by continuous and procedural assignments): the
  router drives the link with assign in tb_top_g4, and the grade 3 pix_driver code can
  write the same signals. The pix agents are passive in grade 4, so no driver is built
  and nothing writes them twice at run time. Not silenced, to leave grade 3 files alone.
