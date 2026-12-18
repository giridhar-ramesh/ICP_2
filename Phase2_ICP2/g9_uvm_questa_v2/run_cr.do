# -----------------------------------------------------------------------------
# run_cr.do: one run of the constrained-random test (round 1, 18 Dec).
# Same flow as run_v3.do (assertion checkers bound with g9_binds), but with
# tb_top_cr: FLATTEN_FIFO_DEPTH comes from the command line, and the state
# probe and stall-chain covers are bound in. Known-bug mode is ON by default,
# because the FC stale-product bug (B-01) would fail most random images.
#
#   do run_cr.do                                       <- g9_cr_test, random seed, kb, depth 128
#   do run_cr.do g9_cr_test rtl 12345 kb 128           <- repeat one run exactly
#   do run_cr.do g9_cr_test rtl random kb 128 1        <- step 1: one image
#   do run_cr.do g9_cr_test rtl random kb 128 10       <- step 2: ten images
#   do run_cr.do g9_cr_test rtl random kb 128 20 +CR_RST=CR_RST_FC_WAIT
#                                                      <- step 3: every image resets FC in WAIT_INPUT
#
# Arguments, in order (leave out from the right):
#   1 TEST    g9_cr_test
#   2 DUT     rtl (Group 7 as delivered), fixed (with our bug fixes) or stub
#   3 SEED    random, or a number to repeat a run
#   4 KB      kb (default) or no
#   5 DEPTH   FLATTEN_FIFO_DEPTH, default 128
#   6 IMAGES  number of images; leave out (or 0) for random 30..60
#   7 EXTRA   one more plusarg, e.g. +CR_SCEN=SC_STALL or +CR_RST=CR_RST_FC_DONE
#
# Results: results/cr_s<seed>_d<depth>_<kb>_<date>_<time>/  with the same
# files as run_v3.do (run.log, waves.wlf, ucdb, functional.txt, code.txt,
# assertions.txt, html/). The first lines of run.log give seed, depth and the
# bench's git commit, so any run can be repeated exactly.
# -----------------------------------------------------------------------------
quietly set TEST   g9_cr_test
quietly set DUT    rtl
quietly set SEED   random
quietly set KB     kb
quietly set DEPTH  128
quietly set IMAGES 0
quietly set EXTRA  +CR_NO_EXTRA
if {$argc >= 1} { quietly set TEST   $1 }
if {$argc >= 2} { quietly set DUT    $2 }
if {$argc >= 3} { quietly set SEED   $3 }
if {$argc >= 4} { quietly set KB     $4 }
if {$argc >= 5} { quietly set DEPTH  $5 }
if {$argc >= 6} { quietly set IMAGES $6 }
if {$argc >= 7} { quietly set EXTRA  $7 }

if {$SEED == "random"} {
    expr {srand([clock clicks])}
    quietly set SEED [expr {int(rand() * 2147483646) + 1}]
}

# Bench version, so a seed can be tied to the code it ran on
quietly set COMMIT unknown
catch {quietly set COMMIT [exec git rev-parse --short HEAD]}

catch {quit -sim}
if {![file exists work]} { vlib work }
vmap work work

quietly set STAMP [clock format [clock seconds] -format %Y%m%d_%H%M%S]
# Each plusarg is its own Tcl variable: Tcl passes a variable as ONE vsim argument
if {$KB == "kb"} {
    quietly set KBARG  "+uvm_set_type_override=g9_env,g9_env_kb"
    quietly set SVAARG "+G9_KB_SVA"
} else {
    quietly set KBARG  "+G9_KB_OFF"
    quietly set SVAARG "+G9_KB_SVA_OFF"
}
if {$IMAGES > 0} {
    quietly set IMGARG "+CR_IMAGES=$IMAGES"
} else {
    quietly set IMGARG "+CR_IMAGES_RANDOM"
}
quietly set OUTDIR results/cr_s${SEED}_d${DEPTH}_${KB}_${STAMP}
file mkdir $OUTDIR
echo "Results of this run go to: $OUTDIR"

# DUT
if {$DUT == "fixed"} {
    # Group 7 RTL with our fixes for B-01, B-02, B-03 (dut/rtl_fixed, 18 Dec)
    vlog -sv -timescale 1ns/1ps +cover=bcesf +incdir+dut/rtl_fixed/conv -f rtl/rtl_files_fixed.f
} elseif {$DUT == "stub"} {
    vlog -sv -timescale 1ns/1ps stub/cnn_integration_top_stub.sv
} else {
    vlog -sv -timescale 1ns/1ps +cover=bcesf +incdir+dut/rtl/conv -f rtl/rtl_files.f
}
for {set i 0} {$i < 10} {incr i} {
    file copy -force dut/rtl/fullyconnected/Data/weights_$i.txt weights_$i.txt
}

# Testbench: the normal package, then the random-test package and tb_top_cr
vlog -sv -timescale 1ns/1ps +incdir+tb+tb/common+tb/agents/reset_agent+tb/agents/pix_agent+tb/agents/result_agent+tb/env+tb/tests+tb/cr \
    tb/if/clk_rst_if.sv tb/if/pix_if.sv tb/if/result_if.sv \
    tb/g9_pkg_v2.sv \
    tb/cr/g9_probe.sv tb/cr/g9_cr_sva.sv tb/cr/g9_cr_pkg.sv \
    tb/tb_top_cr.sv

# Assertion checkers and their bind module (unchanged from v3)
vlog -sv -timescale 1ns/1ps +incdir+tb/sva \
    tb/sva/g9_vr_checker.sv tb/sva/g9_core_sva.sv tb/sva/g9_lb_sva.sv tb/sva/g9_mp_sva.sv \
    tb/sva/g9_conv_sva.sv tb/sva/g9_flat_sva.sv tb/sva/g9_in_sva.sv tb/sva/g9_fc_sva.sv \
    tb/sva/g9_binds.sv

vsim -onfinish stop -voptargs=+acc -coverage -assertdebug -sv_seed $SEED \
    -GFLATTEN_DEPTH=$DEPTH \
    -wlf $OUTDIR/waves.wlf -l $OUTDIR/run.log \
    +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_LOW +UVM_TESTNAME=$TEST $KBARG $SVAARG $IMGARG $EXTRA \
    "+RUNDIR=[pwd]" \
    work.tb_top_cr work.g9_binds

echo "RUN INFO: test=$TEST seed=$SEED depth=$DEPTH kb=$KB images=$IMAGES extra=$EXTRA commit=$COMMIT"

do waves_cr.do
file copy -force waves_cr.do $OUTDIR/waves.do

run -all

quietly set RUNNAME cr_s${SEED}_d${DEPTH}
coverage save -testname $RUNNAME $OUTDIR/$RUNNAME.ucdb
vcover report -details -cvg -output $OUTDIR/functional.txt $OUTDIR/$RUNNAME.ucdb
vcover report -code bcesf   -output $OUTDIR/code.txt       $OUTDIR/$RUNNAME.ucdb
vcover report -details -assert -directive -output $OUTDIR/assertions.txt $OUTDIR/$RUNNAME.ucdb
vcover report -html -details -output $OUTDIR/html          $OUTDIR/$RUNNAME.ucdb

echo ""
echo "RUN INFO: test=$TEST seed=$SEED depth=$DEPTH kb=$KB images=$IMAGES extra=$EXTRA commit=$COMMIT"
echo "Saved in $OUTDIR : run.log waves.wlf waves.do $RUNNAME.ucdb functional.txt code.txt assertions.txt html/"
echo "To repeat this run exactly:  do run_cr.do $TEST $DUT $SEED $KB $DEPTH $IMAGES $EXTRA"
