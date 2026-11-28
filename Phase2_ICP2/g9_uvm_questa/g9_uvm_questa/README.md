# g9_uvm_questa: Group 9 UVM testbench, ready to run in QuestaSim

Everything needed is in this folder: our testbench (`tb/`) and a copy of
Group 7's DUT (`dut/`: RTL from integration commit 5115e9d, the FC weights,
their Python fixed-point model and their MNIST sample 0, 1 and 6 vectors).

## Run (QuestaSim on Windows)

1. Download the repo from GitHub (Code -> Download ZIP) and extract it.
2. Open QuestaSim. In the Transcript:
   ```
   cd //stu.net.lth.se/<your-id>/Desktop/ICP_2-main/Phase2_ICP2/g9_uvm_questa
   do run.do g9_smoke_test
   ```
3. Other tests: `do run.do g9_known_images_test`, `do run.do g9_base_test`.
   With the stand-in core instead of Group 7's: `do run.do g9_base_test stub`.

## Tests

| Test | What it does |
|---|---|
| g9_base_test | Reset, check the core raises s_axis_tready |
| g9_smoke_test | MNIST sample 6, expect -35 10 4 3 84 19 -18 9 41 39 (class 4), latency 391 cycles |
| g9_known_images_test | Samples 0, 6, 1 back to back, then again with input gaps and random fc_out_ready |
| g9_image_types_test | All 0, all 255, 4 impulses, stripes, checkerboard, sparse (F-CO-04), checked against the Python model |
| g9_random_test | 20 random-type images with random input gaps and random fc_out_ready, checked against the Python model |
| g9_repeat_test | Same image 4 times per type (back to back, after idle, after reset) after an all-255 image: checks results do not depend on the previous image |

## Reference model

The scoreboard asks Group 7's fixed-point model (`dut/Behavioral_model/fixed_point_model.py`)
for the expected scores of every image, through `ref/g9_ref.py`. It needs Python with numpy
on the PATH as `python`. At start-up the model is checked against the sample 6 golden
result; the log says "self-check on sample 6 OK". If Python can't be run, the TB warns and
falls back to the three known answers.

- Different Python: `+PYTHON=C:/path/to/python.exe` on the vsim line in run.do
- Known answers only: `+REF=known`

## Layout

```
run.do / run.sh     compile + run (Questa GUI / Linux shell)
rtl/rtl_files.f     list of Group 7 files to compile
dut/                copy of Group 7's DUT, weights, Python model and sample data
ref/                g9_ref.py: bridge from the scoreboard to Group 7's Python model
stub/               stand-in core (not Group 7's design), for TB-only runs
tb/                 testbench: interfaces, agents, env, scoreboard, tests
```

`work/`, `modelsim.ini`, `vsim.wlf`, `transcript` and the `weights_*.txt`
copies in this folder are made by Questa or run.do. Don't upload them.
