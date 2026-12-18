# -----------------------------------------------------------------------------
# regression_cr.do: the constrained-random regression (round 1, 18 Dec).
# Runs g9_cr_test on NSEEDS seeds, known-bug mode always on, merges the runs,
# and can merge in an earlier regression (for example the 18 Dec v3 one) so
# the coverage report shows the combined picture.
#
#   do regression_cr.do
#
# Settings below:
#   NSEEDS    number of random runs (plan: 3 first to see the spread, then 10..20)
#   SEEDS     fixed seeds to use instead (leave empty for new random seeds)
#   DEPTHS    FLATTEN_FIFO_DEPTH values, used in turn (round 1: only 128)
#   MERGE_IN  an earlier merged.ucdb to merge in, or "" for none
#   WAVES     1 = save a waveform per run (slower, more disk)
#
# Output: results/regression_cr_<date>_<time>/
#   cr_s<seed>_d<depth>/   one folder per run (run.log, ucdb, reports)
#   merged.ucdb            all runs (plus MERGE_IN) merged
#   summary.txt            one line per run, with seed, depth and git commit
#   functional.txt code.txt assertions.txt html/   merged reports
# Any run can be repeated exactly with the command printed in summary.txt.
# -----------------------------------------------------------------------------

set NSEEDS   3
set SEEDS    {}
set DEPTHS   {128}
set MERGE_IN ""
# e.g. set MERGE_IN results/regression_v3_20261218_145627/merged.ucdb
set WAVES    0
# rtl = Group 7's RTL as delivered, fixed = with our fixes (dut/rtl_fixed).
# With "fixed", set KBMODE 0: no known bugs are left to excuse.
set DUT      rtl
set KBMODE   1

onbreak  {resume}
onerror  {resume}

catch {quit -sim}
if {![file exists work]} { vlib work }
vmap work work

set COMMIT unknown
catch {set COMMIT [exec git rev-parse --short HEAD]}

if {[llength $SEEDS] == 0} {
    expr {srand([clock clicks])}
    for {set i 0} {$i < $NSEEDS} {incr i} {
        lappend SEEDS [expr {int(rand() * 2147483646) + 1}]
    }
}

set REGDIR results/regression_cr_${DUT}_[clock format [clock seconds] -format %Y%m%d_%H%M%S]
file mkdir $REGDIR
echo "Random regression results go to: $REGDIR"
echo "Seeds: $SEEDS   depths: $DEPTHS   DUT: $DUT   known-bug mode: $KBMODE   bench commit: $COMMIT"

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
vlog -sv -timescale 1ns/1ps +incdir+tb+tb/common+tb/agents/reset_agent+tb/agents/pix_agent+tb/agents/result_agent+tb/env+tb/tests+tb/cr \
    tb/if/clk_rst_if.sv tb/if/pix_if.sv tb/if/result_if.sv \
    tb/g9_pkg_v2.sv \
    tb/cr/g9_probe.sv tb/cr/g9_cr_sva.sv tb/cr/g9_cr_pkg.sv \
    tb/tb_top_cr.sv
vlog -sv -timescale 1ns/1ps +incdir+tb/sva \
    tb/sva/g9_vr_checker.sv tb/sva/g9_core_sva.sv tb/sva/g9_lb_sva.sv tb/sva/g9_mp_sva.sv \
    tb/sva/g9_conv_sva.sv tb/sva/g9_flat_sva.sv tb/sva/g9_in_sva.sv tb/sva/g9_fc_sva.sv \
    tb/sva/g9_binds.sv

# ---- run --------------------------------------------------------------------
if {$KBMODE} {
    set KBARG  "+uvm_set_type_override=g9_env,g9_env_kb"
    set SVAARG "+G9_KB_SVA"
    set KBWORD kb
} else {
    set KBARG  "+G9_KB_OFF"
    set SVAARG "+G9_KB_SVA_OFF"
    set KBWORD no
}
set results {}
set k 0
foreach seed $SEEDS {
    set depth [lindex $DEPTHS [expr {$k % [llength $DEPTHS]}]]
    incr k
    set name cr_s${seed}_d${depth}
    set out  $REGDIR/$name
    file mkdir $out
    echo "=================== $name ==================="

    if {$WAVES} {
        vsim -onfinish stop -voptargs=+acc -coverage -sv_seed $seed -GFLATTEN_DEPTH=$depth \
            -wlf $out/waves.wlf -l $out/run.log \
            +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_LOW +UVM_TESTNAME=g9_cr_test $KBARG $SVAARG \
            "+RUNDIR=[pwd]" work.tb_top_cr work.g9_binds
        do waves_cr.do
        file copy -force waves_cr.do $out/waves.do
    } else {
        vsim -onfinish stop -coverage -sv_seed $seed -GFLATTEN_DEPTH=$depth -l $out/run.log \
            +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_LOW +UVM_TESTNAME=g9_cr_test $KBARG $SVAARG \
            "+RUNDIR=[pwd]" work.tb_top_cr work.g9_binds
    }
    run -all
    coverage save -testname $name $out/$name.ucdb
    quit -sim
    vcover report -details -cvg -output $out/functional.txt $out/$name.ucdb
    vcover report -details -assert -directive -output $out/assertions.txt $out/$name.ucdb

    # counts from the log
    set fh [open $out/run.log]; set txt [read $fh]; close $fh
    set n_err 0; set n_fat 0; set n_kb 0; set n_new 0; set n_img 0; set n_ra 0; set n_rf 0
    regexp {UVM_ERROR :\s*(\d+)} $txt -> n_err
    regexp {UVM_FATAL :\s*(\d+)} $txt -> n_fat
    regexp {exact known bug\s*:\s*(\d+)} $txt -> n_kb
    regexp {NEW mismatch \(not the bug\)\s*:\s*(\d+)} $txt -> n_new
    regexp {CR images\s*:\s*(\d+)} $txt -> n_img
    regexp {resets asked / fired:\s*(\d+)\s*/\s*(\d+)} $txt -> n_ra n_rf
    set n_sva   [regexp -all {\*\* Error} $txt]
    set n_kbsva [regexp -all {G9_SVA_KB} $txt]
    if {$n_err == 0 && $n_fat == 0 && $n_sva == 0} { set verdict PASS } else { set verdict FAIL }
    lappend results [format "%-22s %-5s images=%-3s resets=%s/%-3s UVM_ERROR=%-3s FATAL=%-2s KNOWN_BUG=%-3s NEW=%-3s SVA=%-3s KB_SVA=%-4s  repeat: do run_cr.do g9_cr_test %s %s %s %s" \
        $name $verdict $n_img $n_rf $n_ra $n_err $n_fat $n_kb $n_new $n_sva $n_kbsva $DUT $seed $KBWORD $depth]
}

# ---- merge and report -------------------------------------------------------
set ucdbs [glob $REGDIR/*/*.ucdb]
if {$MERGE_IN != "" && [file exists $MERGE_IN]} {
    lappend ucdbs $MERGE_IN
    echo "Merging in $MERGE_IN"
}
vcover merge -out $REGDIR/merged.ucdb {*}$ucdbs
vcover report -details -cvg  -output $REGDIR/functional.txt $REGDIR/merged.ucdb
vcover report -code bcesf    -output $REGDIR/code.txt       $REGDIR/merged.ucdb
vcover report -details -assert -directive -output $REGDIR/assertions.txt $REGDIR/merged.ucdb
vcover report -html -details -output $REGDIR/html           $REGDIR/merged.ucdb

set fh [open $REGDIR/summary.txt w]
puts $fh "DUT: $DUT   known-bug mode: $KBMODE   bench commit: $COMMIT   seeds: $SEEDS   depths: $DEPTHS   merged in: $MERGE_IN"
foreach line $results { puts $fh $line }
close $fh

echo ""
echo "===================== RANDOM REGRESSION SUMMARY ====================="
echo "bench commit: $COMMIT"
foreach line $results { echo $line }
echo "--------------------------------------------------------------------"
echo "Everything is in $REGDIR (merged: functional.txt code.txt assertions.txt html/index.html)"
echo "===================================================================="
