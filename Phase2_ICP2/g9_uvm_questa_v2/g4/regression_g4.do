# -----------------------------------------------------------------------------
# regression_g4.do: grade 4 regression (directed + constrained-random), one
# merged coverage database at the end.
#
#   do g4/regression_g4.do            (from the bench folder g9_uvm_questa_v2)
#
# Runs (edit the lists below to change them):
#   directed  all 13 grade 4 tests at 2 cores (incl. closure images); round_robin at 3 cores;
#             smoke and round_robin at 1 core (F-IR-18)
#   random    g9_g4_cr_test: NSEEDS2 seeds at 2 cores, NSEEDS3 at 3 cores,
#             NSEEDS1 at 1 core, CR_PKGS packages each
#   aimed     g9_g4_cr_test with +G4_STALL_OFF (no core stalls, fast DMA
#             mix) and with +G4_RST_OFF (no resets, long packages), 1 seed each
#
# Output: results/regression_g4_<date>_<time>/
#   summary.txt        one line per run: PASS/FAIL, UVM errors, SVA failures
#   merged.ucdb        all runs merged
#   functional.txt     covergroups (grade 3 core groups + grade 4 router groups)
#   code.txt           code coverage
#   assertions.txt     assertions and covers
#   html/              browsable report
#   <run>/             one folder per run: run.log and <run>.ucdb
# No waves are saved (rerun one test with run_g4.do for waves).
# Takes about 30-40 minutes on the lab PC (the 1024-image package is ~5).
# Remember to SAVE this file after editing it before running it again.
# -----------------------------------------------------------------------------

set NSEEDS2  10
set NSEEDS3  3
set NSEEDS1  3
set CR_PKGS  25
set SEEDS    {}
set DIRECTED {g9_g4_smoke_test g9_g4_byte_order_test g9_g4_round_robin_test g9_g4_packages_test
              g9_g4_core_stall_test g9_g4_reset_test g9_g4_dma_gaps_test g9_g4_tlast_test
              g9_g4_busy_test g9_g4_short_package_test g9_g4_pkg_zero_test g9_g4_big_package_test
              g9_g4_closure_test}

onbreak  {resume}
onerror  {resume}

catch {quit -sim}
if {![file exists work]} { vlib work }
vmap work work

set COMMIT unknown
catch {set COMMIT [exec git rev-parse --short HEAD]}

expr {srand([clock clicks])}
proc newseed {} { return [expr {int(rand() * 2147483646) + 1}] }

set REGDIR results/regression_g4_[clock format [clock seconds] -format %Y%m%d_%H%M%S]
file mkdir $REGDIR
echo "Grade 4 regression results go to: $REGDIR   (bench commit $COMMIT)"

# ---- compile once (NUM_ACCEL is set per run with -G) -------------------------
vlog -sv -timescale 1ns/1ps +cover=bcesf +incdir+dut/rtl_fixed/conv -f rtl/rtl_files_fixed.f
vlog -sv -timescale 1ns/1ps +cover=bcesf g4/tb/g9_g4_dut.sv
for {set i 0} {$i < 10} {incr i} {
    file copy -force dut/rtl/fullyconnected/Data/weights_$i.txt weights_$i.txt
}
vlog -sv -timescale 1ns/1ps +incdir+tb/sva+g4/tb+g4/env+g4/agents/pix_agent+g4/agents/dma_agent+tb/common+tb/agents/reset_agent+tb/agents/pix_agent+tb/agents/result_agent+tb/env+tb/tests \
    tb/if/clk_rst_if.sv tb/if/pix_if.sv tb/if/result_if.sv g4/if/dma_if.sv \
    g4/tb/g9_g4_pkg.sv g4/tb/tb_top_g4.sv
vlog -sv -timescale 1ns/1ps +incdir+tb/sva \
    tb/sva/g9_vr_checker.sv tb/sva/g9_core_sva.sv tb/sva/g9_lb_sva.sv tb/sva/g9_mp_sva.sv \
    tb/sva/g9_conv_sva.sv tb/sva/g9_flat_sva.sv tb/sva/g9_in_sva.sv tb/sva/g9_fc_sva.sv \
    g4/sva/g9_router_sva.sv g4/sva/g9_binds_g4.sv

# ---- the run list: {test nacc seed extra-plusargs} ---------------------------
set RUNS {}
foreach t $DIRECTED { lappend RUNS [list $t 2 [newseed] {}] }
lappend RUNS [list g9_g4_round_robin_test 3 [newseed] {}]
lappend RUNS [list g9_g4_smoke_test       1 [newseed] {}]
lappend RUNS [list g9_g4_round_robin_test 1 [newseed] {}]
for {set i 0} {$i < $NSEEDS2} {incr i} { lappend RUNS [list g9_g4_cr_test 2 [newseed] [list +G4_PKGS=$CR_PKGS]] }
for {set i 0} {$i < $NSEEDS3} {incr i} { lappend RUNS [list g9_g4_cr_test 3 [newseed] [list +G4_PKGS=$CR_PKGS]] }
for {set i 0} {$i < $NSEEDS1} {incr i} { lappend RUNS [list g9_g4_cr_test 1 [newseed] [list +G4_PKGS=$CR_PKGS]] }
lappend RUNS [list g9_g4_cr_test 2 [newseed] [list +G4_PKGS=$CR_PKGS +G4_STALL_OFF]]
lappend RUNS [list g9_g4_cr_test 2 [newseed] [list +G4_PKGS=$CR_PKGS +G4_RST_OFF]]

set SUMMARY [open $REGDIR/summary.txt w]
puts $SUMMARY "Grade 4 regression [clock format [clock seconds]]   bench commit $COMMIT"
puts $SUMMARY [format "%-4s %-26s %-3s %-11s %-28s %-6s %-6s %-6s %s" "#" test N seed extra result uvm_er sva_fl exact]
close $SUMMARY

set UCDBS {}
set NFAIL 0
set n 0
foreach r $RUNS {
    incr n
    lassign $r TEST NACC SEED EXTRA
    set TAG ""
    foreach e $EXTRA { if {![string match "+G4_PKGS*" $e]} { append TAG "_[string trimleft [string tolower $e] +]" } }
    set RUNNAME g4_${TEST}_n${NACC}_s${SEED}${TAG}
    set RUNDIR $REGDIR/$RUNNAME
    file mkdir $RUNDIR
    echo "==== run $n of [llength $RUNS]: $RUNNAME"
    vsim -onfinish stop -voptargs=+acc -coverage -sv_seed $SEED -GNUM_ACCEL=$NACC \
        -l $RUNDIR/run.log \
        +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_LOW +UVM_TESTNAME=$TEST +G9_KB_SVA_OFF \
        "+RUNDIR=[pwd]" {*}$EXTRA \
        work.tb_top_g4 work.g9_binds_g4
    run -all
    coverage save -testname $RUNNAME $RUNDIR/$RUNNAME.ucdb
    quit -sim
    lappend UCDBS $RUNDIR/$RUNNAME.ucdb

    # PASS = UVM_ERROR 0, UVM_FATAL 0, no assertion failure, results checked
    set uerr ?; set ufat ?; set exact ?; set sva 0
    if {![catch {open $RUNDIR/run.log r} fh]} {
        set log [read $fh]; close $fh
        regexp {UVM_ERROR :\s+(\d+)} $log -> uerr
        regexp {UVM_FATAL :\s+(\d+)} $log -> ufat
        regexp {exact match\s+:\s+(\d+)} $log -> exact
        set sva [regexp -all {\[G9_SVA\]} $log]
    }
    if {$uerr == "0" && $ufat == "0" && $sva == 0} { set res PASS } else { set res FAIL; incr NFAIL }
    set SUMMARY [open $REGDIR/summary.txt a]
    puts $SUMMARY [format "%-4s %-26s %-3s %-11s %-28s %-6s %-6s %-6s %s" $n $TEST $NACC $SEED [join $EXTRA " "] $res $uerr $sva $exact]
    close $SUMMARY
}

# ---- merge and report --------------------------------------------------------
vcover merge -out $REGDIR/merged.ucdb {*}$UCDBS
vcover report -details -cvg -output $REGDIR/functional.txt $REGDIR/merged.ucdb
vcover report -code bcesf   -output $REGDIR/code.txt       $REGDIR/merged.ucdb
vcover report -details -assert -directive -output $REGDIR/assertions.txt $REGDIR/merged.ucdb
vcover report -html -details -output $REGDIR/html          $REGDIR/merged.ucdb

set SUMMARY [open $REGDIR/summary.txt a]
puts $SUMMARY ""
puts $SUMMARY "Runs: [llength $RUNS]   FAIL: $NFAIL"
close $SUMMARY
echo ""
echo "Grade 4 regression done: [llength $RUNS] runs, $NFAIL failed. See $REGDIR/summary.txt"
echo "Merged: $REGDIR/merged.ucdb (functional.txt, code.txt, assertions.txt, html/)"
