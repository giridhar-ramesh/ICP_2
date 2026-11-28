//------------------------------------------------------------------------------
// tb_top (grade 3)
//
// Makes the 10 ns clock, creates the interfaces, connects one
// cnn_integration_top (FLATTEN_FIFO_DEPTH = 128), puts the virtual interfaces
// in the config db and starts the test.
//
// Core port names are from Group 7's spec. Check them against their RTL
// (and the clock/reset names) the first time we compile with the real core.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_top;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import g9_pkg::*;

    // Clock and reset
    clk_rst_if i_clk_rst_if();
    initial i_clk_rst_if.clk = 1'b0;
    always #5ns i_clk_rst_if.clk = ~i_clk_rst_if.clk;

    // Core 0 ports
    pix_if    i_pix_if0    (.clk(i_clk_rst_if.clk), .rst_n(i_clk_rst_if.rst_n));
    result_if i_result_if0 (.clk(i_clk_rst_if.clk), .rst_n(i_clk_rst_if.rst_n));

    // DUT
    cnn_integration_top #(.FLATTEN_FIFO_DEPTH(128)) dut (
        .clk           (i_clk_rst_if.clk),
        .rst_n         (i_clk_rst_if.rst_n),
        .s_axis_tdata  (i_pix_if0.data),
        .s_axis_tvalid (i_pix_if0.valid),
        .s_axis_tready (i_pix_if0.ready),
        .fc_out_data   (i_result_if0.data),
        .fc_out_valid  (i_result_if0.valid),
        .fc_out_ready  (i_result_if0.ready)
    );

    // STEP 1 ONLY: no pix or result agent yet, so hold the inputs idle.
    // Delete this block in step 2 when those agents start driving.
    initial begin
        i_pix_if0.valid    = 1'b0;
        i_pix_if0.data     = 8'h00;
        i_result_if0.ready = 1'b1;
    end

    initial begin
        uvm_config_db #(virtual clk_rst_if)::set(null, "uvm_test_top", "clk_rst_vif", i_clk_rst_if);
        uvm_config_db #(virtual pix_if)    ::set(null, "uvm_test_top", "pix_vif0",    i_pix_if0);
        uvm_config_db #(virtual result_if) ::set(null, "uvm_test_top", "result_vif0", i_result_if0);
        run_test("g9_base_test");
    end
endmodule : tb_top
