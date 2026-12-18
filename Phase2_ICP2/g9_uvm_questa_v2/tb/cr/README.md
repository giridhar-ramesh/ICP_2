# Constrained-random tests, round 1 (18 Dec 2026)

Round 1 of the plan "Constrained-random plan: grade 3 bench": random image
spacing (K1), random fc_out_ready patterns (K2) and resets aimed at FSM states
or stalls (K3), with coverage that shows each knob reached its corners.

No existing file changes. The random test has its own package, its own top
(`tb_top_cr`) and its own scripts; every older test and script works as before.

## Files

| File | What it is |
| --- | --- |
| `tb/cr/g9_cr_pkg.sv` | Package with the classes below; imports `g9_pkg` |
| `tb/cr/g9_cr_knobs.svh` | All random knobs for one image: `rand` fields, legal ranges, `dist` weights per scenario |
| `tb/cr/pix_driver_cr.svh` | Pixel driver that drops the rest of an image on any reset (also during an input gap). Swapped in by factory override |
| `tb/cr/g9_cr_seqs.svh` | `ready_burst_seq` (fc_out_ready patterns) and `reset_state_seq` (waits for a target state on the probe, then resets) |
| `tb/cr/g9_cr_coverage.svh` | New covergroups: scenario, spacing, ready-low periods, reset by state, FIFO fill levels, FIFO depth |
| `tb/cr/g9_cr_test.svh` | `g9_cr_test`: picks the knobs per image, logs one line per image, starts the sequences |
| `tb/cr/g9_probe.sv` | Read-only probe interface (FSM states, FIFO counts, L6/L7). The only file that knows Group 7's internal names, together with its bind in `tb_top_cr.sv` |
| `tb/cr/g9_cr_sva.sv` | Stall-chain cover directives (L9 back to L1) |
| `tb/tb_top_cr.sv` | Copy of `tb_top` with `FLATTEN_DEPTH` as a parameter, plus the binds for the probe and the covers |
| `run_cr.do` | One random run |
| `regression_cr.do` | Several random runs, merged |
| `waves_cr.do` | Wave window for `tb_top_cr` (adds the probe signals) |

The scenario choice per image is in `g9_cr_test` itself instead of a separate
virtual sequence: the test already has every sequencer handle and helper task,
so a separate class added nothing.

## Lab steps

In the QuestaSim transcript, from `g9_uvm_questa_v2`:

1. **Step 1, one image**
   `do run_cr.do g9_cr_test rtl random kb 128 1`
   Check: compiles, `UVM_ERROR : 0`, one `CR image 1/1: ...` line, the image passes.
   Open the wave window: the probe signals (fc_state, FIFO counts) move.

2. **Step 2, ten images**
   `do run_cr.do g9_cr_test rtl random kb 128 10`
   Check: `UVM_ERROR : 0` (B-01 mismatches show as KNOWN_BUG, not errors),
   ten `CR image` lines with different scenarios and ready patterns,
   the random-stimulus coverage table at the end has numbers.

3. **Step 3, reset in FC WAIT_INPUT**
   `do run_cr.do g9_cr_test rtl random kb 128 20 +CR_RST=CR_RST_FC_WAIT`
   Check: in `assertions.txt`, `c_rst_fc_wait` has hits; in the code coverage
   report, fc_layer FSM transition WAIT_INPUT -> IDLE is no longer 0;
   the `g9_cr_test summary` shows resets fired. Then the same with
   `+CR_RST=CR_RST_L6_STALL` and `+CR_RST=CR_RST_L7_STALL` for the two
   `c_reset_in_stall` covers (C-02).

4. **First random round**
   `do regression_cr.do` (3 seeds by default). Look at the per-run coverage
   table and the merged `functional.txt`, then set `NSEEDS` to 10..20 and
   `MERGE_IN` to the 18 Dec v3 `merged.ucdb`.

A failing run is repeated exactly with the command printed at the end of the
run (and in `summary.txt` for regressions):
`do run_cr.do g9_cr_test rtl <seed> kb <depth> <images> <extra>`

## Plusargs of g9_cr_test

| Plusarg | Effect |
| --- | --- |
| `+CR_IMAGES=<n>` | Number of images (default: random 30..60) |
| `+CR_SCEN=<name>` | Same scenario for every image: `SC_BURST`, `SC_TRICKLE`, `SC_STALL`, `SC_RESET`, `SC_CORNER` |
| `+CR_RST=<name>` | Reset every image at one target: `CR_RST_MID_IMAGE`, `CR_RST_CONV_ROUND1`, `CR_RST_FC_WAIT`, `CR_RST_FC_COMPUTE`, `CR_RST_FC_DONE`, `CR_RST_L6_STALL`, `CR_RST_L7_STALL` |

## Things to watch in the first runs

- **Latency assertion (A-CO-04)** only checks images that run alone, so it
  should behave as in the v3 regression. If it fires, compare with the waveform
  before calling it a DUT problem.
- **No-deadlock assertion (A-CO-05, 800 free cycles)**: long trickle images may
  get close. If it fires, measure the real worst case first.
- **Reset with two images in flight**: the scoreboard drops every pending image
  on reset. Check that no "result with no image pending" error appears.
- **Run time**: 30 to 60 images with long ready-low bursts can take several
  minutes per run. Use `+CR_IMAGES=` to keep step runs short.
- Checked before the lab only with the slang SystemVerilog compiler (whole
  bench, Group 7's RTL and the IEEE UVM library: 0 errors). Nothing here has
  been simulated yet, so the first Questa compile may still show a
  tool-specific message.
