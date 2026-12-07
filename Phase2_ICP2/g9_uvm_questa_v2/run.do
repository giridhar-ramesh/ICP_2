# -----------------------------------------------------------------------------
# run.do: compile and run the Group 9 UVM testbench from the QuestaSim GUI
# (Windows or Linux). Type these in the Questa Transcript window:
#
#   cd H:/Documents/ICP_2/Phase2_ICP2/g9_uvm_questa
#   do run.do g9_smoke_test                    <- Group 7's real RTL, random seed
#   do run.do g9_repeat_test rtl 1608458333    <- same, with a fixed seed
#   do run.do g9_base_test stub                <- stand-in core (no Group 7 RTL)
#
# Every run gets its own folder:  results/<test>_s<seed>_<date>_<time>/
#   run.log          the transcript of the run
#   waves.wlf        the waveform (timing diagram)
#   waves.do         the wave window layout, to open waves.wlf again
#   <test>_s<seed>.ucdb  coverage database of the run
#   functional.txt   covergroups, every bin
#   code.txt         code coverage of Group 7's RTL
#   html/index.html  both coverage reports as web pages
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
if {$argc >= 1} { quietly set TEST $1 }
if {$argc >= 2} { quietly set DUT  $2 }
if {$argc >= 3} { quietly set SEED $3 }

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
quietly set OUTDIR results/${TEST}_s${SEED}_${STAMP}
file mkdir $OUTDIR
echo "Results of this run go to: $OUTDIR"

# DUT
if {$DUT == "stub"} {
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
    tb/g9_pkg.sv tb/tb_top.sv

# +RUNDIR: full path of this folder, for the Python reference model
# -onfinish stop: when the test ends, Questa stays open (no "finish?" popup)
# -voptargs=+acc: keeps signals visible so they can go in the wave window
# -wlf: where the waveform is saved; -l: where the transcript is saved
vsim -onfinish stop -voptargs=+acc -coverage -sv_seed $SEED \
    -wlf $OUTDIR/waves.wlf -l $OUTDIR/run.log \
    +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_MEDIUM +UVM_TESTNAME=$TEST \
    "+RUNDIR=[pwd]" \
    work.tb_top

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
vcover report -html -details -output $OUTDIR/html          $OUTDIR/$RUNNAME.ucdb

echo ""
echo "Saved in $OUTDIR : run.log waves.wlf waves.do $RUNNAME.ucdb functional.txt code.txt html/"
echo "(waves.wlf is complete once you type 'quit -sim' or start the next run)"
