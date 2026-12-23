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
| `if/dma_if.sv` | 32-bit DMA stream + pkg_size_in + busy; L-DMA rules L-01..L-05 on our stimulus (`stim_rules_on` = 0 while a test sends illegal stimulus on purpose: pkg_zero, short_package case 2) |
| `sva/g9_router_sva.sv` | router checker R-01..R-15 + covers RC-01..11, bound into router_input_multi by g9_binds_g4; DUT signals only (formal-ready) |
| `agents/dma_agent/` | item = one package; driver (beat gaps, tlast modes, timeout), monitor (beats + PKG_START on the cycle the router leaves IDLE) |
| `agents/pix_agent/link_px_item.svh` | one pixel on a router-to-core link |

Grade 4 copies of grade 3 files (diff against the original to see the change):

| Copy | Original | Change |
|---|---|---|
| `agents/pix_agent/pix_monitor_g4.svh` | `tb/agents/pix_agent/pix_monitor.svh` | extra per-pixel port `ap_px` |
| `env/g9_env_config_g4.svh` | `tb/env/g9_env_config.svh` | arrays `[MAX_CORES]` instead of `[2]` |
| `env/g9_env_g4.svh` | `tb/env/g9_env.svh` | same, plus core 2 connections |
| `env/g9_scoreboard_g4.svh` | `tb/env/g9_scoreboard.svh` | same, plus core 2 imports |
| `sva/g9_binds_g4.sv` | `tb/sva/g9_binds.sv` | module g9_binds_g4; A-CO-05 limit 3000 above depth 128 (grade 3 open item 1; longest wait measured 2632 at 512); also binds g9_router_sva |

`MAX_CORES = 3` is defined in `g9_g4_pkg`.

## Router assertions (23 Dec 2026)

`sva/g9_router_sva.sv`, bound into router_input_multi. R-01..R-10 are the plan's rules;
R-11..R-15 were added after the cross-check with the design-spec router properties:

| ID | Rule |
|---|---|
| R-11 | a package delivers exactly 784 x pkg_size bytes before the router goes idle |
| R-12 | no byte reaches a core unless an accepted byte is waiting for it |
| R-13 | image n of a package goes to core n mod NUM_ACCEL, from core 0, counted from delivered bytes |
| R-14 | every byte a core takes is the next byte of the last accepted beat, [7:0] first |
| R-15 | no new beat is accepted while bytes of the previous one still wait |

Verilator 23 Dec: all 12 tests pass with the checker bound (0 failures). Each router
mutant is caught by an assertion on its first wrong byte: byte swap by R-14, start on
core 1 by R-13, end on tlast by R-11.

## Not done yet (plan steps 3 to 8)

One g9_coverage per core (grade 3 core coverage watches core 0 only).

## Regression result (Questa, 23 Dec 2026)

33/33 PASS, functional 96.52%, code 97.01% (router 100%), 274 assertions 0
failures, covers 267/278 (every cover hit on at least one core). Open bins:
cg_gap ROW_END (cannot happen in grade 4: DMA gaps come only before byte 0 of a
beat, the row-end pixel is byte 3), cg_stall_g4 both_blocked, cg_score/cg_winner
(closed with g9_g4_closure_test below).

## Bug injection and closure images (23 Dec 2026)

g4/bugs/: four broken routers, see g4/bugs/README.md. run_g4.do takes a 5th
argument (bug name); g4/run_bugs_g4.do runs all four and writes CAUGHT/MISSED.
g9_g4_closure_test: grade 3's 14 closure images (closure_data/) as 1-image
packages on core 0, then all 14 as one package over every core. Added to
regression_g4.do.

## Random test and regression (23 Dec 2026)

g4/tb/g9_g4_cr_test.svh: g9_g4_knobs (per package: pkg_size 1-20, image kinds incl.
zero/impulse/biased, DMA gaps, tlast, per-core fc_out_ready pattern, spacing, reset
none 85% / idle / mid-beat / image boundary / mid-package / during a stall) and
g9_g4_cr_test. Plusargs +G4_PKGS=<n> (default 25), +G4_RST_OFF, +G4_STALL_OFF.
One run: `do g4/run_g4.do g9_g4_cr_test <seed> <N> +G4_PKGS=25`.
Full regression (12 directed at N=2, round_robin N=3, smoke/round_robin N=1, 10+3+3
random seeds at N=2/3/1, 2 aimed random runs, merged report):
`do g4/regression_g4.do` -> results/regression_g4_<stamp>/summary.txt, merged.ucdb.
Verilator 23 Dec: 8 seeds at N=2, 2 at N=1, 2 at N=3, 20 packages each, all pass.
Fixed on the way: dma_driver missed a 1-cycle reset that came during a DMA gap and
kept sending the cut package (testbench bug, not the DUT).
Expected warnings: grade 3 m_cov "result valid only <392 edges after its last
pixel" when input gaps were in the image (A-CO-04 applies only without gaps).

## Grade 4 covergroups (23 Dec 2026)

g4/env/g9_g4_coverage.svh (m_g4cov in g9_g4_env) watches dma_if, every pix_if and
result_if each clock and fills the plan section 8 groups: cg_pkg, cg_route_coreK,
cg_router_fsm, cg_dma_gap, cg_dma_tlast, cg_stall_g4, cg_parallel, cg_reset_g4,
cg_reset_next_coreK, cg_limits. Each test prints a "Grade 4 functional coverage"
table at the end. Verilator: all 12 tests still pass at N=2, smoke and round_robin at
N=1. Directed tests leave open: packages of 6-20, stalls of 1000+ cycles, most reset
positions; the random test is meant to fill those.

## Questa status (22 Dec 2026, QuestaSim 2022.1)

All four tests pass at NUM_ACCEL 2, round robin also at 3: 0 UVM errors, 0 routing
mismatches, every result exact, no [G9_SVA] failures. Known warnings, all harmless:
- vlog-13314 (port kind defaults to var): Group 7 RTL and checker files, same as grade 3
- vsim-3015 PCDPC on flat_fifo_count: grade 3 bind widens a 10-bit count, same as grade 3
- vsim-3838 (i_pix_if valid/data written by continuous and procedural assignments): the
  router drives the link with assign in tb_top_g4, and the grade 3 pix_driver code can
  write the same signals. The pix agents are passive in grade 4, so no driver is built
  and nothing writes them twice at run time. Not silenced, to leave grade 3 files alone.
