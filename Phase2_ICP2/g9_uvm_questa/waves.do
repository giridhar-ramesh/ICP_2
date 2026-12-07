# waves.do: the signals shown in the wave window.
# Used by run.do and regression.do, and copied into each results folder so a
# saved waveform can be opened again later:
#   vsim -view results/<run folder>/waves.wlf
#   do results/<run folder>/waves.do
add wave -divider "clock / reset"
add wave /tb_top/i_clk_rst_if/clk /tb_top/i_clk_rst_if/rst_n
add wave -divider "pixels in (core 0)"
add wave /tb_top/i_pix_if0/valid /tb_top/i_pix_if0/ready
add wave -radix hex /tb_top/i_pix_if0/data
add wave -divider "result (core 0)"
add wave /tb_top/i_result_if0/valid /tb_top/i_result_if0/ready
add wave -radix hex /tb_top/i_result_if0/data
