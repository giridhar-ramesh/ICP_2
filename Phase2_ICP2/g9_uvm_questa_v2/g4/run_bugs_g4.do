# -----------------------------------------------------------------------------
# g4/run_bugs_g4.do: bug injection for grade 4. Runs one test on each broken
# copy of router_input_multi (g4/bugs/<bug>/) and checks that the bench FAILS.
#
#   do g4/run_bugs_g4.do          (from the bench folder g9_uvm_questa_v2)
#
# A bug counts as CAUGHT when the run has at least one UVM_ERROR/UVM_FATAL or
# one [G9_SVA] assertion failure. The summary also says which checker saw it
# first: router assertion (R-xx), router model, or scoreboard.
# Output: results/bugs_g4_<date>_<time>/summary.txt and one run.log per bug.
# At the end the real router is compiled back into work, so the next normal
# run is clean (run_g4.do recompiles it anyway).
# -----------------------------------------------------------------------------

# bug  test that should catch it
set BUGS {
    {m1_byte_swap     g9_g4_smoke_test}
    {m2_start_core1   g9_g4_round_robin_test}
    {m3_end_on_tlast  g9_g4_tlast_test}
    {m4_drop_byte     g9_g4_byte_order_test}
}
set SEED 1
set NACC 2

onbreak  {resume}
onerror  {resume}
catch {quit -sim}
if {![file exists work]} { vlib work }
vmap work work

set REGDIR results/bugs_g4_[clock format [clock seconds] -format %Y%m%d_%H%M%S]
file mkdir $REGDIR
echo "Bug injection results go to: $REGDIR"

vlog -sv -timescale 1ns/1ps +incdir+dut/rtl_fixed/conv -f rtl/rtl_files_fixed.f
vlog -sv -timescale 1ns/1ps g4/tb/g9_g4_dut.sv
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

set SUMMARY [open $REGDIR/summary.txt w]
puts $SUMMARY "Grade 4 bug injection [clock format [clock seconds]]"
puts $SUMMARY [format "%-18s %-26s %-8s %-7s %-7s %s" bug test result uvm_er sva_fl "first message"]
close $SUMMARY

set NMISS 0
foreach b $BUGS {
    lassign $b BUG TEST
    set RUNDIR $REGDIR/$BUG
    file mkdir $RUNDIR
    echo "==== bug $BUG, test $TEST (must FAIL)"
    vlog -sv -timescale 1ns/1ps g4/bugs/$BUG/router_input_multi.sv
    vsim -onfinish stop -voptargs=+acc -sv_seed $SEED -GNUM_ACCEL=$NACC -l $RUNDIR/run.log \
        +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_LOW +UVM_TESTNAME=$TEST +G9_KB_SVA_OFF \
        "+RUNDIR=[pwd]" work.tb_top_g4 work.g9_binds_g4
    run -all
    quit -sim

    set uerr ?; set ufat ?; set sva 0; set first "-"
    if {![catch {open $RUNDIR/run.log r} fh]} {
        set log [read $fh]; close $fh
        regexp {UVM_ERROR :\s+(\d+)} $log -> uerr
        regexp {UVM_FATAL :\s+(\d+)} $log -> ufat
        set sva [regexp -all {\[G9_SVA\]} $log]
        foreach line [split $log "\n"] {
            if {[regexp {\[G9_SVA\]|UVM_ERROR @|UVM_FATAL @} $line]} {
                set first [string range [string trim $line] 0 160]
                break
            }
        }
    }
    if {($uerr != "0" && $uerr != "?") || ($ufat != "0" && $ufat != "?") || $sva > 0} {
        set res CAUGHT
    } else {
        set res MISSED; incr NMISS
    }
    set SUMMARY [open $REGDIR/summary.txt a]
    puts $SUMMARY [format "%-18s %-26s %-8s %-7s %-7s %s" $BUG $TEST $res $uerr $sva $first]
    close $SUMMARY
}

# real router back into work
vlog -sv -timescale 1ns/1ps +incdir+dut/rtl_fixed/conv dut/rtl_fixed/router/router_input_multi.sv

set SUMMARY [open $REGDIR/summary.txt a]
puts $SUMMARY ""
puts $SUMMARY "Bugs: [llength $BUGS]   MISSED: $NMISS"
close $SUMMARY
echo ""
echo "Bug injection done: [llength $BUGS] bugs, $NMISS missed. See $REGDIR/summary.txt"
