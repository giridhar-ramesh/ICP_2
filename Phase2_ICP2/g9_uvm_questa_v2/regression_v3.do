# -----------------------------------------------------------------------------
# regression_v3.do: like regression_v2.do, plus the assertion checkers
#   - tb/sva compiled and bound (g9_binds as a second top)
#   - in known-bug mode +G9_KB_SVA: known-bug assertions are counted in the
#     KB_SVA column and do not fail a run; any other assertion error does
#   - assertions.txt per run and merged (assertions + cover directives)
#
# regression_v2.do: like regression.do, plus
#   - g9_coverage_closure_test
#   - known-bug mode (set KB 1 below): results that exactly match Group 7's
#     FC stale-product bug are counted (KNOWN_BUG column), not errors; only a
#     NEW problem fails a run
# Compiles tb/g9_pkg_v2.sv. regression.do is not changed.
#
# In the Questa Transcript:
#   cd H:/Documents/ICP_2/Phase2_ICP2/g9_uvm_questa
#   do regression_v3.do
#
# Output: one folder per regression, results/regression_<date>_<time>/
#   <test>_s<seed>/           one folder per run, same files as run.do makes:
#       run.log waves.wlf waves.do <test>_s<seed>.ucdb functional.txt code.txt
#   merged.ucdb               all runs merged
#   summary.txt               pass/fail table (also printed at the end)
#   functional.txt            covergroups, every bin (all runs merged)
#   code.txt                  code coverage of Group 7's RTL (merged)
#   html/index.html           merged reports as web pages
#
# Set WAVES to 0 below to skip saving waveforms (faster, less disk).
# -----------------------------------------------------------------------------

# test name and seed, one run per line. Fixed seeds so a failure can be re-run
# exactly with:  do run.do <test> rtl <seed>
set RUNS {
    {g9_smoke_test          1}
    {g9_known_images_test   1}
    {g9_image_types_test    1}
    {g9_random_test         1}
    {g9_random_test         2}
    {g9_random_test         3}
    {g9_random_test         1348424725}
    {g9_repeat_test         1608458333}
    {g9_reset_test          1}
    {g9_backpressure_test   1}
    {g9_coverage_closure_test 1}
}

# 1 = known-bug mode on for every run, 0 = plain scoreboard (like regression.do)
set KB 0

# rtl   = Group 7's RTL as delivered (dut/rtl)
# fixed = the same RTL with our fixes for B-01, B-02, B-03 (dut/rtl_fixed).
#         Run it with KB 0: with the bugs fixed, every result must match the
#         model exactly and no known-bug assertion may fire.
set DUT fixed

set WAVES 1

# Keep going when a test stops on $finish or an error
onbreak  {resume}
onerror  {resume}

catch {quit -sim}
if {![file exists work]} { vlib work }
vmap work work

set REGDIR results/regression_v3_${DUT}_[clock format [clock seconds] -format %Y%m%d_%H%M%S]
file mkdir $REGDIR
echo "Regression results go to: $REGDIR"

# ---- compile once -----------------------------------------------------------
if {$DUT == "fixed"} {
    # Group 7 RTL with our fixes for B-01, B-02, B-03 (dut/rtl_fixed, 18 Dec)
    vlog -sv -timescale 1ns/1ps +cover=bcesf +incdir+dut/rtl_fixed/conv -f rtl/rtl_files_fixed.f
} else {
    vlog -sv -timescale 1ns/1ps +cover=bcesf +incdir+dut/rtl/conv -f rtl/rtl_files.f
}
for {set i 0} {$i < 10} {incr i} {
    file copy -force dut/rtl/fullyconnected/Data/weights_$i.txt weights_$i.txt
}
vlog -sv -timescale 1ns/1ps +incdir+tb+tb/common+tb/agents/reset_agent+tb/agents/pix_agent+tb/agents/result_agent+tb/env+tb/tests \
    tb/if/clk_rst_if.sv tb/if/pix_if.sv tb/if/result_if.sv \
    tb/g9_pkg_v2.sv tb/tb_top.sv

# Assertion checkers (tb/sva) and the bind module that attaches them
vlog -sv -timescale 1ns/1ps +incdir+tb/sva \
    tb/sva/g9_vr_checker.sv tb/sva/g9_core_sva.sv tb/sva/g9_lb_sva.sv tb/sva/g9_mp_sva.sv \
    tb/sva/g9_conv_sva.sv tb/sva/g9_flat_sva.sv tb/sva/g9_in_sva.sv tb/sva/g9_fc_sva.sv \
    tb/sva/g9_binds.sv

# ---- run every test ---------------------------------------------------------
set results {}
foreach r $RUNS {
    set test [lindex $r 0]
    set seed [lindex $r 1]
    set name ${test}_s${seed}
    # two separate variables: Tcl passes each as ONE vsim argument
    if {$KB} {
        set KBARG  "+uvm_set_type_override=g9_env,g9_env_kb"
        set SVAARG "+G9_KB_SVA"
    } else {
        set KBARG  "+G9_KB_OFF"
        set SVAARG "+G9_KB_SVA_OFF"
    }
    set out  $REGDIR/$name
    file mkdir $out
    echo "=================== $name ==================="

    if {$WAVES} {
        vsim -onfinish stop -voptargs=+acc -coverage -sv_seed $seed \
            -wlf $out/waves.wlf -l $out/run.log \
            +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_LOW +UVM_TESTNAME=$test $KBARG $SVAARG \
            "+RUNDIR=[pwd]" work.tb_top work.g9_binds
        do waves.do
        file copy -force waves.do $out/waves.do
    } else {
        vsim -onfinish stop -coverage -sv_seed $seed -l $out/run.log \
            +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_LOW +UVM_TESTNAME=$test $KBARG $SVAARG \
            "+RUNDIR=[pwd]" work.tb_top work.g9_binds
    }
    run -all
    coverage save -testname $name $out/$name.ucdb
    quit -sim
    vcover report -details -cvg -output $out/functional.txt $out/$name.ucdb
    vcover report -code bcesf   -output $out/code.txt       $out/$name.ucdb
    vcover report -details -assert -directive -output $out/assertions.txt $out/$name.ucdb

    # read the counts from the log
    set fh [open $out/run.log]; set txt [read $fh]; close $fh
    set n_err 0; set n_fat 0; set n_mis 0
    regexp {UVM_ERROR :\s*(\d+)} $txt -> n_err
    regexp {UVM_FATAL :\s*(\d+)} $txt -> n_fat
    regexp {MISMATCH\s*:\s*(\d+)} $txt -> n_mis
    set n_sva [regexp -all {\*\* Error} $txt]
    set n_kbsva [regexp -all {G9_SVA_KB} $txt]
    set n_kb 0; set n_new 0
    regexp {exact known bug\s*:\s*(\d+)} $txt -> n_kb
    regexp {NEW mismatch \(not the bug\)\s*:\s*(\d+)} $txt -> n_new
    if {$n_err == 0 && $n_fat == 0 && $n_sva == 0} { set verdict PASS } else { set verdict FAIL }
    lappend results [format "%-26s %-11s %-5s  UVM_ERROR=%-3s FATAL=%-2s SB_MISMATCH=%-3s KNOWN_BUG=%-3s NEW=%-3s SVA=%-3s KB_SVA=%s" \
        $test $seed $verdict $n_err $n_fat $n_mis $n_kb $n_new $n_sva $n_kbsva]
}

# ---- merge and report -------------------------------------------------------
vcover merge -out $REGDIR/merged.ucdb {*}[glob $REGDIR/*/*.ucdb]
vcover report -details -cvg  -output $REGDIR/functional.txt $REGDIR/merged.ucdb
vcover report -code bcesf    -output $REGDIR/code.txt       $REGDIR/merged.ucdb
vcover report -details -assert -directive -output $REGDIR/assertions.txt $REGDIR/merged.ucdb
vcover report -html -details -output $REGDIR/html           $REGDIR/merged.ucdb

set fh [open $REGDIR/summary.txt w]
foreach line $results { puts $fh $line }
close $fh

echo ""
echo "======================== REGRESSION SUMMARY ========================"
foreach line $results { echo $line }
echo "--------------------------------------------------------------------"
echo "Everything is in $REGDIR (merged: functional.txt code.txt assertions.txt html/index.html)"
echo "===================================================================="
