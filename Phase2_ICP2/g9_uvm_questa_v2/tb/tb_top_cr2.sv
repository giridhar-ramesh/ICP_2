//------------------------------------------------------------------------------
// tb_top_cr2  (constrained-random round 2, 19 Dec): tb_top_cr that imports
// g9_cr2_pkg so the factory knows g9_cr2_test. Everything else is the same.
//
// Original header of tb_top_cr:
//
// Same as tb_top.sv, with three additions for the random tests:
//   - FLATTEN_DEPTH is a parameter, set per run with  vsim -GFLATTEN_DEPTH=<n>
//     (default 128, the value every earlier run used)
//   - binds the read-only state probe (g9_probe) and the stall-chain covers
//     (g9_cr_sva) into cnn_integration_top
//   - imports g9_cr_pkg so the factory knows g9_cr_test
// tb_top.sv is not changed; run.do / run_v2.do / run_v3.do still use it.
// Load together with g9_binds (the assertion checkers), as run_cr.do does.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_top_cr2;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import g9_pkg::*;
    import g9_cr_pkg::*;
    import g9_cr2_pkg::*;

    parameter int FLATTEN_DEPTH = 128;

    // Clock and reset
    clk_rst_if i_clk_rst_if();
    initial i_clk_rst_if.clk = 1'b0;
    always #5ns i_clk_rst_if.clk = ~i_clk_rst_if.clk;

    // Core 0 ports
    pix_if    i_pix_if0    (.clk(i_clk_rst_if.clk), .rst_n(i_clk_rst_if.rst_n));
    result_if i_result_if0 (.clk(i_clk_rst_if.clk), .rst_n(i_clk_rst_if.rst_n));

    // DUT
    cnn_integration_top #(.FLATTEN_FIFO_DEPTH(FLATTEN_DEPTH)) dut (
        .clk           (i_clk_rst_if.clk),
        .rst_n         (i_clk_rst_if.rst_n),
        .s_axis_tdata  (i_pix_if0.data),
        .s_axis_tvalid (i_pix_if0.valid),
        .s_axis_tready (i_pix_if0.ready),
        .fc_out_data   (i_result_if0.data),
        .fc_out_valid  (i_result_if0.valid),
        .fc_out_ready  (i_result_if0.ready)
    );

    initial begin
        uvm_config_db #(virtual clk_rst_if)::set(null, "uvm_test_top", "clk_rst_vif", i_clk_rst_if);
        uvm_config_db #(virtual pix_if)    ::set(null, "uvm_test_top", "pix_vif0",    i_pix_if0);
        uvm_config_db #(virtual result_if) ::set(null, "uvm_test_top", "result_vif0", i_result_if0);
        uvm_config_db #(int unsigned)      ::set(null, "*",            "flatten_depth", FLATTEN_DEPTH);
        // The probe is bound inside the DUT; set it here, before run_test,
        // so it is in the config db before any build_phase runs
        uvm_config_db #(virtual g9_probe_if)::set(null, "*",          "probe_vif",   dut.u_g9_probe.i_probe_if);
        $display("tb_top_cr2: FLATTEN_FIFO_DEPTH = %0d", FLATTEN_DEPTH);
        run_test("g9_cr2_test");
    end

    //--------------------------------------------------------------------------
    // Binds for the random tests. Internal names are Group 7's (same paths as in
    // tb/sva/g9_binds.sv). Counts are widened to 16 bits here so the probe
    // ports match.
    //--------------------------------------------------------------------------
    bind cnn_integration_top g9_probe u_g9_probe (
        .clk            (clk),
        .rst_n          (rst_n),
        .conv_state     (u_conv_top.u_conv_ctrl.state),
        .fc_state       (u_fc_layer.state),
        .in_addr        (16'(u_input_interface.addr_reg)),
        .in_fifo_count  (16'(u_input_interface.fifo_count)),
        .mp_fifo_count  (16'(u_maxpool.u_out.count)),
        .flat_fifo_count(16'(u_flatten.u_fifo.count)),
        .res_valid      (fc_out_valid),
        .res_ready      (fc_out_ready),
        .l6_valid       (conv_out_valid),
        .l6_ready       (conv_out_ready),
        .l7_valid       (mp_out_valid),
        .l7_ready       (mp_out_ready)
    );

    bind cnn_integration_top g9_cr_sva u_g9_cr_sva (
        .clk(clk), .rst_n(rst_n),
        .l1_valid(s_axis_tvalid),   .l1_ready(s_axis_tready),
        .l2_valid(input_out_valid), .l2_ready(input_out_ready),
        .l3_valid(quant_out_valid), .l3_ready(quant_out_ready),
        .l4_valid(line_tap_valid),  .l4_ready(tap_ready),
        .l5_valid(win_out_valid),   .l5_ready(win_out_ready),
        .l6_valid(conv_out_valid),  .l6_ready(conv_out_ready),
        .l7_valid(mp_out_valid),    .l7_ready(mp_out_ready),
        .l8_valid(flat_out_valid),  .l8_ready(flat_out_ready),
        .l9_valid(fc_out_valid),    .l9_ready(fc_out_ready)
    );
endmodule : tb_top_cr2
