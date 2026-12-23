# -----------------------------------------------------------------------------
# g4/run_g4.do: one grade 4 test (router_input_multi + NUM_ACCEL cores)
#
# Run it from the bench folder (it uses dut/, ref/ and the grade 3 tb/ files
# from there, read only):
#   cd H:/Downloads/ICP2_V3/ICP_2/Phase2_ICP2/g9_uvm_questa_v2
#   do g4/run_g4.do g9_g4_smoke_test
#   do g4/run_g4.do g9_g4_round_robin_test 1          <- fixed seed
#   do g4/run_g4.do g9_g4_round_robin_test 1 3        <- NUM_ACCEL = 3 build
#   do g4/run_g4.do g9_g4_big_package_test random 2 +G9_BIG_PKG=64   <- extra plusarg
#   do g4/run_g4.do g9_g4_smoke_test 1 2 {} m1_byte_swap   <- on a broken router
#
# Nothing of grade 3 is recompiled into a different form: the grade 4 bench is
# its own package g9_g4_pkg and its own bind module g9_binds_g4.
#
# Arguments: test, seed (or "random"), NUM_ACCEL (default 2), and optionally
# one extra plusarg passed to vsim (e.g. +G9_BIG_PKG=64; {} for none), and
# optionally a bug name: the run then uses g4/bugs/<bug>/router_input_multi.sv
# instead of the real router (bug injection, see g4/bugs/README.md). The bench
# must FAIL on every bug.
# Always the fixed RTL (dut/rtl_fixed), FLATTEN_FIFO_DEPTH 512, known-bug mode
# off (grade 4 plan, section 1). The core assertions (g9_binds) are bound into
# every core by g9_binds_g4; A-CO-05's limit follows the FIFO depth (3000 at 512).
#
# Every run gets its own folder: results/g4_<test>_n<NUM_ACCEL>_s<seed>_<date>_<time>/
#   run.log, waves.wlf, waves.do, <run>.ucdb, functional.txt, code.txt,
#   assertions.txt, html/   (same as run_v3.do)
# Remember to SAVE this file after editing it before running it again.
# -----------------------------------------------------------------------------
quietly set TEST g9_g4_smoke_test
quietly set SEED random
quietly set NACC 2
if {$argc >= 1} { quietly set TEST $1 }
if {$argc >= 2} { quietly set SEED $2 }
if {$argc >= 3} { quietly set NACC $3 }
quietly set EXTRA ""
if {$argc >= 4} { quietly set EXTRA $4 }
quietly set BUG ""
if {$argc >= 5} { quietly set BUG $5 }

if {$SEED == "random"} {
    expr {srand([clock clicks])}
    quietly set SEED [expr {int(rand() * 2147483646) + 1}]
}

catch {quit -sim}
if {![file exists work]} { vlib work }
vmap work work

quietly set STAMP  [clock format [clock seconds] -format %Y%m%d_%H%M%S]
quietly set BUGTAG ""
if {$BUG != ""} { quietly set BUGTAG "_BUG_${BUG}" }
quietly set OUTDIR results/g4_${TEST}_n${NACC}_s${SEED}${BUGTAG}_${STAMP}
file mkdir $OUTDIR
echo "Results of this run go to: $OUTDIR"

# DUT: fixed RTL (router files are unchanged copies of Group 7's) + our wrapper
vlog -sv -timescale 1ns/1ps +cover=bcesf +incdir+dut/rtl_fixed/conv -f rtl/rtl_files_fixed.f
vlog -sv -timescale 1ns/1ps +cover=bcesf g4/tb/g9_g4_dut.sv
# Bug injection: compile the broken router over the real one
if {$BUG != ""} {
    if {![file exists g4/bugs/$BUG/router_input_multi.sv]} {
        echo "No such bug: g4/bugs/$BUG/router_input_multi.sv"
        return
    }
    echo "*** BUG INJECTION: router_input_multi replaced by g4/bugs/$BUG (this run must FAIL) ***"
    vlog -sv -timescale 1ns/1ps +cover=bcesf g4/bugs/$BUG/router_input_multi.sv
}

for {set i 0} {$i < 10} {incr i} {
    file copy -force dut/rtl/fullyconnected/Data/weights_$i.txt weights_$i.txt
}

# Testbench: g9_g4_pkg. The g4/ folders come first in the include path, so a
# grade 4 file is always taken from g4/; the rest are the grade 3 files.
vlog -sv -timescale 1ns/1ps +incdir+tb/sva+g4/tb+g4/env+g4/agents/pix_agent+g4/agents/dma_agent+tb/common+tb/agents/reset_agent+tb/agents/pix_agent+tb/agents/result_agent+tb/env+tb/tests \
    tb/if/clk_rst_if.sv tb/if/pix_if.sv tb/if/result_if.sv g4/if/dma_if.sv \
    g4/tb/g9_g4_pkg.sv g4/tb/tb_top_g4.sv

# Assertion checkers: the grade 3 core checkers (bound into every
# cnn_integration_top) and the grade 4 router checker (router_input_multi)
vlog -sv -timescale 1ns/1ps +incdir+tb/sva \
    tb/sva/g9_vr_checker.sv tb/sva/g9_core_sva.sv tb/sva/g9_lb_sva.sv tb/sva/g9_mp_sva.sv \
    tb/sva/g9_conv_sva.sv tb/sva/g9_flat_sva.sv tb/sva/g9_in_sva.sv tb/sva/g9_fc_sva.sv \
    g4/sva/g9_router_sva.sv g4/sva/g9_binds_g4.sv

vsim -onfinish stop -voptargs=+acc -coverage -assertdebug -sv_seed $SEED \
    -GNUM_ACCEL=$NACC \
    -wlf $OUTDIR/waves.wlf -l $OUTDIR/run.log \
    +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_MEDIUM +UVM_TESTNAME=$TEST +G9_KB_SVA_OFF \
    "+RUNDIR=[pwd]" {*}$EXTRA \
    work.tb_top_g4 work.g9_binds_g4

# Waves: DMA side, router state, each link and result
add wave -divider DMA
add wave sim:/tb_top_g4/i_dma_if/*
add wave -divider ROUTER
add wave sim:/tb_top_g4/dut/u_router_input/state
add wave sim:/tb_top_g4/dut/u_router_input/target_accel
add wave sim:/tb_top_g4/dut/u_router_input/image_cnt
add wave sim:/tb_top_g4/dut/u_router_input/beat_cnt
add wave sim:/tb_top_g4/dut/u_router_input/byte_idx
add wave sim:/tb_top_g4/dut/u_router_input/pkg_size_latched
add wave -divider LINKS
add wave sim:/tb_top_g4/link_data sim:/tb_top_g4/link_valid sim:/tb_top_g4/link_ready
add wave -divider RESULTS
add wave sim:/tb_top_g4/fc_valid sim:/tb_top_g4/fc_ready
write format wave $OUTDIR/waves.do

run -all

quietly set RUNNAME g4_${TEST}_n${NACC}_s${SEED}${BUGTAG}
coverage save -testname $RUNNAME $OUTDIR/$RUNNAME.ucdb
vcover report -details -cvg -output $OUTDIR/functional.txt $OUTDIR/$RUNNAME.ucdb
vcover report -code bcesf   -output $OUTDIR/code.txt       $OUTDIR/$RUNNAME.ucdb
vcover report -details -assert -directive -output $OUTDIR/assertions.txt $OUTDIR/$RUNNAME.ucdb
vcover report -html -details -output $OUTDIR/html          $OUTDIR/$RUNNAME.ucdb

echo ""
echo "Saved in $OUTDIR : run.log waves.wlf waves.do $RUNNAME.ucdb functional.txt code.txt assertions.txt html/"
