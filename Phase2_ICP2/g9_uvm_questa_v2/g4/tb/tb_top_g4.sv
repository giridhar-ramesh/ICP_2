//------------------------------------------------------------------------------
// tb_top_g4 (grade 4)
//
// 10 ns clock, the DMA interface, one passive pix_if per router-to-core link
// and one result_if per core, the DUT wrapper g9_g4_dut, the config db and
// run_test.
//   NUM_ACCEL      number of cores, set per build with  vsim -GNUM_ACCEL=<n>
//                  (2 by default; 1 and 3 are the F-IR-18 builds)
//   FLATTEN_DEPTH  FLATTEN_FIFO_DEPTH of every core (512, what router_top_g5 uses)
// Load together with g9_binds_g4 (core assertions), as g4/run_g4.do does.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_top_g4;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import g9_g4_pkg::*;

    parameter int NUM_ACCEL     = 2;
    parameter int FLATTEN_DEPTH = 512;

    // Clock and reset
    clk_rst_if i_clk_rst_if();
    initial i_clk_rst_if.clk = 1'b0;
    always #5ns i_clk_rst_if.clk = ~i_clk_rst_if.clk;

    // DMA side
    dma_if i_dma_if (.clk(i_clk_rst_if.clk), .rst_n(i_clk_rst_if.rst_n));

    // Packed per-core vectors between the wrapper and the interfaces
    logic [NUM_ACCEL-1:0][7:0]   link_data;
    logic [NUM_ACCEL-1:0]        link_valid, link_ready;
    logic [NUM_ACCEL-1:0][127:0] fc_data;
    logic [NUM_ACCEL-1:0]        fc_valid, fc_ready;

    // DUT
    g9_g4_dut #(.NUM_ACCEL(NUM_ACCEL), .FLATTEN_FIFO_DEPTH(FLATTEN_DEPTH)) dut (
        .clk          (i_clk_rst_if.clk),
        .rst_n        (i_clk_rst_if.rst_n),
        .pkg_size_in  (i_dma_if.pkg_size),
        .s_axis_tdata (i_dma_if.tdata),
        .s_axis_tvalid(i_dma_if.tvalid),
        .s_axis_tready(i_dma_if.tready),
        .s_axis_tlast (i_dma_if.tlast),
        .busy         (i_dma_if.busy),
        .link_data    (link_data),
        .link_valid   (link_valid),
        .link_ready   (link_ready),
        .fc_out_data  (fc_data),
        .fc_out_valid (fc_valid),
        .fc_out_ready (fc_ready)
    );

    // One link monitor interface and one result interface per core
    for (genvar g = 0; g < NUM_ACCEL; g++) begin : g_core
        pix_if    i_pix_if    (.clk(i_clk_rst_if.clk), .rst_n(i_clk_rst_if.rst_n));
        result_if i_result_if (.clk(i_clk_rst_if.clk), .rst_n(i_clk_rst_if.rst_n));

        // The router drives the link; the bench only watches it
        assign i_pix_if.data  = link_data[g];
        assign i_pix_if.valid = link_valid[g];
        assign i_pix_if.ready = link_ready[g];

        assign i_result_if.data  = fc_data[g];
        assign i_result_if.valid = fc_valid[g];
        assign fc_ready[g]       = i_result_if.ready;

        initial begin
            uvm_config_db #(virtual pix_if)   ::set(null, "uvm_test_top", $sformatf("pix_vif%0d", g),    i_pix_if);
            uvm_config_db #(virtual result_if)::set(null, "uvm_test_top", $sformatf("result_vif%0d", g), i_result_if);
        end
    end

    initial begin
        uvm_config_db #(virtual clk_rst_if)::set(null, "uvm_test_top", "clk_rst_vif", i_clk_rst_if);
        uvm_config_db #(virtual dma_if)    ::set(null, "uvm_test_top", "dma_vif",     i_dma_if);
        uvm_config_db #(int unsigned)      ::set(null, "*",            "num_cores",     NUM_ACCEL);
        uvm_config_db #(int unsigned)      ::set(null, "*",            "flatten_depth", FLATTEN_DEPTH);
        $display("tb_top_g4: NUM_ACCEL = %0d, FLATTEN_FIFO_DEPTH = %0d", NUM_ACCEL, FLATTEN_DEPTH);
        run_test("g9_g4_smoke_test");
    end
endmodule : tb_top_g4
