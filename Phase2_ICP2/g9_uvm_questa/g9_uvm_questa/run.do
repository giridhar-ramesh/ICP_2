# -----------------------------------------------------------------------------
# run.do: compile and run the Group 9 UVM testbench from the QuestaSim GUI
# (Windows or Linux). Type these in the Questa Transcript window:
#
#   cd C:/path/to/ICP_2/Phase2_ICP2/g9_uvm
#   do run.do g9_base_test stub     <- stand-in core (no Group 7 RTL needed)
#   do run.do g9_base_test          <- Group 7's real RTL from rtl/rtl_files.f
#
# Run it again after editing files: it closes the old simulation first.
# -----------------------------------------------------------------------------
quietly set TEST g9_base_test
quietly set DUT  rtl
if {$argc >= 1} { quietly set TEST $1 }
if {$argc >= 2} { quietly set DUT  $2 }

# Close a simulation that is still loaded from the last run
catch {quit -sim}

if {![file exists work]} { vlib work }
vmap work work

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
vsim -onfinish stop -voptargs=+acc -coverage -sv_seed random \
    +UVM_NO_RELNOTES +UVM_VERBOSITY=UVM_MEDIUM +UVM_TESTNAME=$TEST \
    "+RUNDIR=[pwd]" \
    work.tb_top

add wave -divider "clock / reset"
add wave /tb_top/i_clk_rst_if/clk /tb_top/i_clk_rst_if/rst_n
add wave -divider "pixels in (core 0)"
add wave /tb_top/i_pix_if0/valid /tb_top/i_pix_if0/ready -radix hex /tb_top/i_pix_if0/data
add wave -divider "result (core 0)"
add wave /tb_top/i_result_if0/valid /tb_top/i_result_if0/ready -radix hex /tb_top/i_result_if0/data

run -all
