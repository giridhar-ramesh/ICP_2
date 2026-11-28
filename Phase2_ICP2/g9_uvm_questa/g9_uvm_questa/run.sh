#!/bin/bash
#------------------------------------------------------------------------------
# Compile and run the Group 9 UVM testbench in QuestaSim.
#
#   source sourceme                      (same as in Lab 3/4)
#   ./run.sh                             g9_base_test, batch, real RTL
#   DUT=stub ./run.sh                    same, with the stand-in core
#   ./run.sh g9_base_test 1234 gui       pick test, seed, GUI
#------------------------------------------------------------------------------
TEST=${1:-g9_base_test}
SEED=${2:-random}
MODE=${3:-batch}

INC="+incdir+tb+tb/common+tb/agents/reset_agent+tb/agents/pix_agent+tb/agents/result_agent+tb/env+tb/tests"

[ -d work ] || vlib work

if [ "$DUT" = "stub" ]; then
    vlog -sv -timescale 1ns/1ps stub/cnn_integration_top_stub.sv || exit 1
else
    vlog -sv -timescale 1ns/1ps +cover=bcesf +incdir+dut/rtl/conv -f rtl/rtl_files.f || exit 1
    # FC layer loads weights_*.txt by bare filename: copy them to the run folder
    cp dut/rtl/fullyconnected/Data/weights_[0-9].txt .
fi

vlog -sv -timescale 1ns/1ps $INC tb/if/clk_rst_if.sv tb/if/pix_if.sv tb/if/result_if.sv \
     tb/g9_pkg.sv tb/tb_top.sv || exit 1

ARGS="-sv_seed $SEED -coverage +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_MEDIUM +UVM_TESTNAME=$TEST +RUNDIR=$PWD +PYTHON=python3"

if [ "$MODE" = "gui" ]; then
    vsim -i work.tb_top $ARGS
else
    vsim -c work.tb_top $ARGS -do "run -all; quit -f" | tee sim_${TEST}.log
fi
