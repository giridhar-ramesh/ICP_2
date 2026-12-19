# -----------------------------------------------------------------------------
# run_cr2.do: one run of the constrained-random test, round 2 (19 Dec).
# Same as run_cr.do (same arguments), but runs g9_cr2_test on tb_top_cr2:
# round 1 knobs plus K4 input gaps, K5 FIFO depth (argument 5) and K6 pixels.
#
#   do run_cr2.do g9_cr2_test fixed random no 128 10
#   do run_cr2.do g9_cr2_test fixed random no 512 10
#   do run_cr2.do g9_cr2_test fixed random no 128 10 +CR_GAP=GAP_VLONG
#
# Results: results/cr2_s<seed>_d<depth>_<kb>_<date>_<time>/
# -----------------------------------------------------------------------------
quietly set TEST   g9_cr2_test
quietly set DUT    fixed
quietly set SEED   random
quietly set KB     no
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
quietly set OUTDIR results/cr2_s${SEED}_d${DEPTH}_${KB}_${STAMP}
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
    tb/cr/g9_probe.sv tb/cr/g9_cr_sva.sv tb/cr/g9_cr_pkg.sv tb/cr/g9_cr2_pkg.sv \
    tb/tb_top_cr2.sv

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
    work.tb_top_cr2 work.g9_binds

echo "RUN INFO: test=$TEST seed=$SEED depth=$DEPTH kb=$KB images=$IMAGES extra=$EXTRA commit=$COMMIT"

do waves_cr2.do
file copy -force waves_cr2.do $OUTDIR/waves.do

run -all

quietly set RUNNAME cr2_s${SEED}_d${DEPTH}
coverage save -testname $RUNNAME $OUTDIR/$RUNNAME.ucdb
vcover report -details -cvg -output $OUTDIR/functional.txt $OUTDIR/$RUNNAME.ucdb
vcover report -code bcesf   -output $OUTDIR/code.txt       $OUTDIR/$RUNNAME.ucdb
vcover report -details -assert -directive -output $OUTDIR/assertions.txt $OUTDIR/$RUNNAME.ucdb
vcover report -html -details -output $OUTDIR/html          $OUTDIR/$RUNNAME.ucdb

echo ""
echo "RUN INFO: test=$TEST seed=$SEED depth=$DEPTH kb=$KB images=$IMAGES extra=$EXTRA commit=$COMMIT"
echo "Saved in $OUTDIR : run.log waves.wlf waves.do $RUNNAME.ucdb functional.txt code.txt assertions.txt html/"
echo "To repeat this run exactly:  do run_cr2.do $TEST $DUT $SEED $KB $DEPTH $IMAGES $EXTRA"
