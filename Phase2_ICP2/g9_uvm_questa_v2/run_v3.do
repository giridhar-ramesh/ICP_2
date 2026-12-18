# -----------------------------------------------------------------------------
# run_v3.do: like run_v2.do, plus the assertion checkers in tb/sva.
#   - compiles tb/sva/*.sv and loads g9_binds as a second top, which binds the
#     checkers into Group 7's RTL (no RTL or tb_top change)
#   - 4th argument "kb" also passes +G9_KB_SVA: known-bug assertions (kb_*)
#     print a [G9_SVA_KB] warning instead of an error
#   - KBARG and SVAARG are kept as two separate words: Tcl passes a variable
#     as ONE vsim argument, so "a +b" in one variable would reach UVM as one
#     plusarg (that broke the first v3 regression, 18 Dec)
#   - writes assertions.txt: every assertion and cover directive with its counts
# run.do and run_v2.do are not changed.
#
#   cd H:/Documents/ICP_2/Phase2_ICP2/g9_uvm_questa
#   do run_v3.do g9_coverage_closure_test             <- new test, random seed
#   do run_v3.do g9_random_test rtl 1 kb              <- any test, known-bug mode
#   do run_v3.do g9_repeat_test rtl 1608458333 kb
#
# 4th argument "kb": known-bug mode. Results that exactly match Group 7's FC
# stale-product bug are counted as KNOWN_BUG instead of UVM_ERROR; anything
# else that is wrong is still an error (NEW_MISMATCH).
#
# Every run gets its own folder:  results/<test>_s<seed>_<date>_<time>/
#   run.log          the transcript of the run
#   waves.wlf        the waveform (timing diagram)
#   waves.do         the wave window layout, to open waves.wlf again
#   <test>_s<seed>.ucdb  coverage database of the run
#   functional.txt   covergroups, every bin
#   code.txt         code coverage of Group 7's RTL
#   assertions.txt   every assertion (pass/fail) and cover directive (hits)
#   html/index.html  the coverage reports as web pages
#
# Open a saved waveform later:
#   vsim -view results/<run folder>/waves.wlf
#   do results/<run folder>/waves.do
#
# Run it again after editing files: it closes the old simulation first.
# -----------------------------------------------------------------------------
quietly set TEST g9_base_test
quietly set DUT  rtl
quietly set SEED random
quietly set KB   no
if {$argc >= 1} { quietly set TEST $1 }
if {$argc >= 2} { quietly set DUT  $2 }
if {$argc >= 3} { quietly set SEED $3 }
if {$argc >= 4} { quietly set KB   $4 }

# Pick the random seed here, so we know it and can put it in the folder name
if {$SEED == "random"} {
    expr {srand([clock clicks])}
    quietly set SEED [expr {int(rand() * 2147483646) + 1}]
}

# Close a simulation that is still loaded from the last run
# (this also finishes writing the last run's waves.wlf)
catch {quit -sim}

if {![file exists work]} { vlib work }
vmap work work

# Results folder for this run
quietly set STAMP  [clock format [clock seconds] -format %Y%m%d_%H%M%S]
if {$KB == "kb"} {
    quietly set KBARG  "+uvm_set_type_override=g9_env,g9_env_kb"
    quietly set SVAARG "+G9_KB_SVA"
    quietly set OUTDIR results/${TEST}_s${SEED}_kb_${STAMP}
} else {
    quietly set KBARG  "+G9_KB_OFF"
    quietly set SVAARG "+G9_KB_SVA_OFF"
    quietly set OUTDIR results/${TEST}_s${SEED}_${STAMP}
}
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

# Group 7's FC layer loads weights_0.txt .. weights_9.txt by bare filename,
# so they must sit in the folder we simulate from. Copy them here.
for {set i 0} {$i < 10} {incr i} {
    file copy -force dut/rtl/fullyconnected/Data/weights_$i.txt weights_$i.txt
}

# Testbench
vlog -sv -timescale 1ns/1ps +incdir+tb+tb/common+tb/agents/reset_agent+tb/agents/pix_agent+tb/agents/result_agent+tb/env+tb/tests \
    tb/if/clk_rst_if.sv tb/if/pix_if.sv tb/if/result_if.sv \
    tb/g9_pkg_v2.sv tb/tb_top.sv

# Assertion checkers (tb/sva) and the bind module that attaches them
vlog -sv -timescale 1ns/1ps +incdir+tb/sva \
    tb/sva/g9_vr_checker.sv tb/sva/g9_core_sva.sv tb/sva/g9_lb_sva.sv tb/sva/g9_mp_sva.sv \
    tb/sva/g9_conv_sva.sv tb/sva/g9_flat_sva.sv tb/sva/g9_in_sva.sv tb/sva/g9_fc_sva.sv \
    tb/sva/g9_binds.sv

# +RUNDIR: full path of this folder, for the Python reference model
# -onfinish stop: when the test ends, Questa stays open (no "finish?" popup)
# -voptargs=+acc: keeps signals visible so they can go in the wave window
# -wlf: where the waveform is saved; -l: where the transcript is saved
# -assertdebug: lets the Assertions and Cover Directives windows show details
vsim -onfinish stop -voptargs=+acc -coverage -assertdebug -sv_seed $SEED \
    -wlf $OUTDIR/waves.wlf -l $OUTDIR/run.log \
    +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_MEDIUM +UVM_TESTNAME=$TEST $KBARG $SVAARG \
    "+RUNDIR=[pwd]" \
    work.tb_top work.g9_binds

do waves.do
file copy -force waves.do $OUTDIR/waves.do

run -all

# Coverage of this run
# -testname gives each run its own name inside the database, so runs can be
# merged later without name clashes
quietly set RUNNAME ${TEST}_s${SEED}
coverage save -testname $RUNNAME $OUTDIR/$RUNNAME.ucdb
vcover report -details -cvg -output $OUTDIR/functional.txt $OUTDIR/$RUNNAME.ucdb
vcover report -code bcesf   -output $OUTDIR/code.txt       $OUTDIR/$RUNNAME.ucdb
vcover report -details -assert -directive -output $OUTDIR/assertions.txt $OUTDIR/$RUNNAME.ucdb
vcover report -html -details -output $OUTDIR/html          $OUTDIR/$RUNNAME.ucdb

echo ""
echo "Saved in $OUTDIR : run.log waves.wlf waves.do $RUNNAME.ucdb functional.txt code.txt assertions.txt html/"
echo "(waves.wlf is complete once you type 'quit -sim' or start the next run)"
