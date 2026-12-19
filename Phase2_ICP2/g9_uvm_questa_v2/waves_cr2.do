# waves_cr.do: wave window for tb_top_cr2 (the random tests). Same signals as
# waves.do, plus the state probe. Copied into each results folder by run_cr.do.
add wave -divider "clock / reset"
add wave /tb_top_cr2/i_clk_rst_if/clk /tb_top_cr2/i_clk_rst_if/rst_n
add wave -divider "pixels in (core 0)"
add wave /tb_top_cr2/i_pix_if0/valid /tb_top_cr2/i_pix_if0/ready
add wave -radix hex /tb_top_cr2/i_pix_if0/data
add wave -divider "result (core 0)"
add wave /tb_top_cr2/i_result_if0/valid /tb_top_cr2/i_result_if0/ready
add wave -radix hex /tb_top_cr2/i_result_if0/data
add wave -divider "probe: FSM states and FIFO levels"
add wave /tb_top_cr2/dut/u_g9_probe/conv_state
add wave /tb_top_cr2/dut/u_g9_probe/fc_state
add wave -radix unsigned /tb_top_cr2/dut/u_g9_probe/in_addr
add wave -radix unsigned /tb_top_cr2/dut/u_g9_probe/in_fifo_count
add wave -radix unsigned /tb_top_cr2/dut/u_g9_probe/mp_fifo_count
add wave -radix unsigned /tb_top_cr2/dut/u_g9_probe/flat_fifo_count
add wave -divider "links L6 / L7"
add wave /tb_top_cr2/dut/u_g9_probe/l6_valid /tb_top_cr2/dut/u_g9_probe/l6_ready
add wave /tb_top_cr2/dut/u_g9_probe/l7_valid /tb_top_cr2/dut/u_g9_probe/l7_ready
