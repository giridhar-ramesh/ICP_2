# Group 7 ICP2 DUT

This SystemVerilog snapshot comes from `integration` in `MarcelMartens/ICP-CNN-group-8`, commit `5115e9d7772a90889325fe5f97c9fb3bc84cdc32`. RTL sources and reference vectors are copied from that commit. The file list and smoke test are included for verification.

## Choose a top

- `router_top_g5` exposes AXI-Lite and 32-bit AXI-Stream. The RTL defaults to two cores and a Flatten FIFO depth of 512. To match the repository's 16-core configuration, set `NUM_ACCEL=16` and `FLATTEN_FIFO_DEPTH=128` on the instance.
- `cnn_integration_top` exposes one 8-bit input pixel per handshake and one 128-bit output per image. Set `FLATTEN_FIFO_DEPTH` explicitly for timing-sensitive tests. The standalone core defaults to 64.

On the full DUT, the default `PKG_SIZE` is 1. Use AXI-Lite address `0x00` to set the number of images before starting a package. Keep it stable through the final output handshake. Send 196 input beats per image with four valid bytes per beat, low byte first. Place input TLAST at the end of the package. Expect four output beats per image, low word first. The first ten bytes are signed class scores and the upper six bytes are zero. Output TLAST marks the final beat of the package.

## Compile and run

Run the simulator from the extracted package root. The ten root-level `weights_0.txt` through `weights_9.txt` are provided because the DUT's FC `$readmemh` calls use bare filenames. For a simulator launched from another run directory, copy those ten files there and adjust the source and include paths as needed.

With Vivado Simulator on PATH:

```text
xvlog -sv -i rtl/conv -f dut.f tb/tb_group8_dut_smoke.sv
xelab tb_group8_dut_smoke -s group8_dut_smoke
xsim group8_dut_smoke -runall
```

The smoke test feeds MNIST sample 6 into the two-core top at the reset-default package size and checks the four output words, TKEEP and TLAST. The expected result is `PASS: Group 8 DUT smoke test`. For your own testbench, compile `dut.f` in order with SystemVerilog enabled, add `rtl/conv` to the include path and elaborate your testbench.

## Reference model

The sample input, intermediate results and expected FC output are under `tb/integration/data/`. The first pixel occupies the lowest byte of the first DMA word. The packed FC result places class 0 in the lowest byte.

`Behavioral_model/fixed_point_model.py` can generate exact integer reference vectors with Python and NumPy. Run from the package root:

```text
python Behavioral_model/fixed_point_model.py --input-hex tb/integration/data/mnist_sample6_input_u8.hex --sample-index 6 --out-dir generated
```

The original weight directory is included for the reference model. RTL weights in the original directory and at the root are identical.



## Three-image test on real CNN cores

The package uses the ICP2 Group 7 identifier. Its RTL is the same ICP1 Grade-5
implementation from Group 8 at integration commit 5115e9d.

From the extracted package root, compile and run:

```text
xvlog -sv -i rtl/conv -f dut.f tb/tb_group7_dut_multicore.sv
xelab tb_group7_dut_multicore -s group7_dut_multicore
xsim group7_dut_multicore -runall
```

This test writes PKG_SIZE=3 through AXI-Lite, then submits MNIST samples 0, 6
and 1 in a single package. It checks all 2,352 pixels and the image-to-core
assignment (core 0, core 1, core 0) on the actual router-to-CNN interfaces.
Core 1 begins its image before the first core 0 result is available. The
test compares the three 128-bit reference results in original input order,
checks all 12 output beats and TKEEP, and checks that TLAST is asserted on
beat 12 only. The output sink introduces backpressure, including at TLAST,
and the test checks that the stalled data and sideband signals stay stable.

Expected completion message starts with `PASS: 588 input beats`. The original
single-image smoke test remains available for a shorter bring-up.

