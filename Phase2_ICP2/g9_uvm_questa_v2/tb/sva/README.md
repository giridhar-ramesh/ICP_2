# tb/sva: Group 9 assertion checkers (grade 3)

The 22 critical rules from "Critical assertions grade 3", written as
SystemVerilog checker modules. Nothing in Group 7's RTL, `tb_top.sv` or the v2
scripts changes: `g9_binds.sv` attaches every checker with `bind`, and
`run_v3.do` / `regression_v3.do` load it as a second top.

## Files

| File | Bound to | Rules (category) |
|---|---|---|
| g9_sva_defs.svh | - | `G9_FAIL` and `G9_KB_FAIL` macros |
| g9_vr_checker.sv | cnn_integration_top, 7 times (links L2 to L8) | AX-01/02 (Protocol), AX-03/04 (Protocol), AX-05/06 (Reset) |
| g9_core_sva.sv | cnn_integration_top | AX-03/04 on the ports, A-CO-11, AX-09, A-RS-01 (Reset), A-CO-03, S-13 (Framing), A-CO-04, A-CO-05, S-11 (Timing) |
| g9_lb_sva.sv | cnn_integration_top | L-04 (Framing) |
| g9_mp_sva.sv | cnn_integration_top (link), maxpool2x2 | M-01 (Framing), M-04 (Bug guard, latent) |
| g9_conv_sva.sv | conv_ctrl, conv_top | C-01, AX-10 (Control and FSM) |
| g9_fc_sva.sv | fc_layer, cnn_integration_top (link) | FC-01 (Control and FSM), K-01c (Bug guard, kb), F-05 (Framing) |
| g9_flat_sva.sv | flatten_fifo | K-02a (Bug guard, kb) |
| g9_in_sva.sv | quant_adapter | K-03a (Bug guard, kb) |
| g9_binds.sv | - | all bind statements |

The existing assertions in `tb/if/result_if.sv` (A-CO-01, the fc_out_valid
half of A-CO-11) and `tb/if/pix_if.sv` stay as they are.

## Run

    do run_v3.do g9_smoke_test                  normal mode
    do run_v3.do g9_known_images_test rtl 1 kb  known-bug mode
    do regression_v3.do                         all 11 runs, known-bug mode on

Each run folder gets `assertions.txt`: every assertion with its pass and fail
counts and every cover directive with its hit count. The regression also
writes a merged `assertions.txt`. A cover is only a real hole if it is 0 in
the merged report.

## Known-bug assertions (kb_*)

`kb_fc_acc_exact` (K-01c), `kb_flat_push_full` (K-02a) and `kb_quant_imgdone`
(K-03a) fail on today's RTL. With `+G9_KB_SVA` (added by the scripts in kb
mode) they print `** Warning: [G9_SVA_KB] KNOWN BUG: ...` and the regression
counts them in the KB_SVA column. Without it they are normal errors and fail
the run. When Group 7 fixes a bug, its kb_ assertion should go silent.

## What to expect in QuestaSim

Checked beforehand in Verilator against Group 7's RTL (13 Dec), with a
stand-in bench that drives like our agents: 10 scenarios covering sample 6
alone, back-to-back images, random gaps and ready, 20000 cycles of ready low,
resets mid-image, while computing, with a result waiting and at 6 points in the
FC, and 12-image streams.

- No assertion outside the kb_ ones fired.
- kb mode: K-01c on every image that follows another image without a reset,
  K-03a on every image. Plain mode: the same messages as errors.
- With FLATTEN_FIFO_DEPTH = 1, K-02a fires on every lost word and A-CO-05
  then reports the resulting hang.
- 77 of 83 cover directives hit. The 6 empty ones: c_imgdone_out (empty
  because of the K-03 bug), c_valid_first on L2 to L4 (rare, needs an input gap
  while the core is stalled), c_reset_in_stall on L6 and L7 (needs a reset
  during long backpressure while images stream in).

Verilator 5.020 cannot parse `##` and `[*N]` sequences, so that check used a
copy with those rewritten as `$past`. The files here are the standard SVA
versions for QuestaSim; they were not changed for the Verilator run.
