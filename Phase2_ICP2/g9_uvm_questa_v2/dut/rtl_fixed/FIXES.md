# Group 7 RTL with Group 9's bug fixes (18 Dec 2026)

`dut/rtl_fixed` is a copy of `dut/rtl` (Group 7, integration commit 5115e9d)
with the three confirmed bugs from our bug report fixed. `dut/rtl` is kept
unchanged, so every run can still be done on the RTL as delivered.
Every changed line is marked `FIX B-0x (Group 9, 18 Dec)` in the code.

| Bug | File | Change |
| --- | --- | --- |
| B-01 FC adds a stale product | `fullyconnected/fullyconnected.sv` | New register `mac_valid_d <= mac_valid`; the accumulator adds on `mac_valid_d`, when `prod_acc` really holds the product of that read. The extra `mac_valid <= 1` in the DONE drain is removed (it only made up for the early add). The two drain cycles stay, so the last product is added before quantizing and the latency does not change. |
| B-02 flatten at FIFO depth 1 | `flatten/flatten.sv`, `flatten/flatten_fifo.sv` | `flatten` stops the build with `$fatal` when `FIFO_DEPTH < 2`. `flatten_fifo` prints an `$error` in simulation if a push ever arrives while full (inside `synthesis translate_off`, so nothing changes in hardware). |
| B-03 img_done on the wrong pixel | `input_interface/input_interface.sv` | `img_done` is now `out_valid && (addr_reg == LAST_ADDR)`, high while pixel 783 is on the output, so quant_adapter latches it together with that pixel. The register that raised it one cycle late is gone. `quant_adapter.sv` is unchanged. |

## How it was checked (Verilator 5.020, our assertion checkers bound in)

Same 10 scenarios as the earlier Verilator runs (sample 6 alone, back to back
with random images, gaps, 20000-cycle stalls, resets in every FC state, 24
random images), `FLATTEN_FIFO_DEPTH = 128`:

| | Group 7 RTL (`dut/rtl`) | Fixed RTL (`dut/rtl_fixed`) |
| --- | --- | --- |
| K-01c (FC sum = bias + sum of input x weight) | 260 failures | 0 |
| K-03a (img_done leaves with pixel 783) | 46 failures | 0 |
| All other assertions, incl. latency 392 and no-deadlock | 0 | 0 |
| Sample 6 right after a random image | `...0adc` (wrong) | `...0add` = Group 7's golden scores |
| Sample 6 results over all scenarios | 2 different values | 1 value, always the golden one |

At depth 1 the fixed flatten stops at elaboration with
`flatten: FIFO_DEPTH = 1, must be 2 or more`. At depth 2 every bug check
passes; the latency assertion (392 edges, written for depth 128) fires
because a 2-entry flatten FIFO adds stall cycles. That is expected and needs a
depth-aware latency check before round 2 of the random plan, not an RTL fix.

## Running on the fixed RTL in Questa

Use `fixed` as the DUT argument and switch known-bug mode off: with the bugs
fixed, every result must match the model exactly and no known-bug check may fire.

    do run_v3.do g9_random_test fixed 1
    do run_cr.do g9_cr_test fixed random no 128 10

In `regression_v3.do` set `DUT fixed` and `KB 0`; in `regression_cr.do` set
`DUT fixed` and `KBMODE 0`.
