`timescale 1ns/1ps
//------------------------------------------------------------------------------
// g9_g4_dut: grade 4 DUT wrapper (our own top, not a Group 7 file)
//
//   DMA 32-bit stream -> router_input_multi -> NUM_ACCEL x cnn_integration_top
//
// No Group 7 module holds exactly router + cores without the output router, so
// this wrapper builds it the same way router_top_g5 does (same parameters,
// same connections), minus router_output_multi and AXI-Lite.
//
// The router's unpacked arrays (out_data/out_valid/out_ready) are brought out
// as packed vectors, one slice per core, so the bench can connect one pix_if
// per router-to-core link. Packed vectors also avoid the Verilator problem with
// unpacked-array inputs (handoff, 19 Dec).
// The cores' debug ports are left unconnected. busy is a port.
//------------------------------------------------------------------------------
module g9_g4_dut #(
    parameter int NUM_ACCEL          = 2,
    parameter int FLATTEN_FIFO_DEPTH = 512,
    parameter int MAX_PACKAGE_SIZE   = 1024,
    parameter int PKG_SIZE_W         = $clog2(MAX_PACKAGE_SIZE + 1),
    parameter int BEATS_PER_IMAGE    = 196
) (
    input  logic                  clk,
    input  logic                  rst_n,

    input  logic [PKG_SIZE_W-1:0] pkg_size_in,

    // DMA input (AXI4-Stream, 32 bit)
    input  logic [31:0]           s_axis_tdata,
    input  logic                  s_axis_tvalid,
    output logic                  s_axis_tready,
    input  logic                  s_axis_tlast,

    output logic                  busy,

    // Router -> core links, one slice per core (watched by the bench)
    output logic [NUM_ACCEL-1:0][7:0] link_data,
    output logic [NUM_ACCEL-1:0]      link_valid,
    output logic [NUM_ACCEL-1:0]      link_ready,

    // Core results, one slice per core
    output logic [NUM_ACCEL-1:0][127:0] fc_out_data,
    output logic [NUM_ACCEL-1:0]        fc_out_valid,
    input  logic [NUM_ACCEL-1:0]        fc_out_ready
);

    logic [7:0] ri_out_data  [NUM_ACCEL];
    logic       ri_out_valid [NUM_ACCEL];
    logic       ri_out_ready [NUM_ACCEL];

    router_input_multi #(
        .DATA_W          (32),
        .DATA_OUT_W      (8),
        .BEATS_PER_IMAGE (BEATS_PER_IMAGE),
        .MAX_PACKAGE_SIZE(MAX_PACKAGE_SIZE),
        .PKG_SIZE_W      (PKG_SIZE_W),
        .NUM_ACCEL       (NUM_ACCEL)
    ) u_router_input (
        .clk          (clk),
        .rst_n        (rst_n),
        .pkg_size_in  (pkg_size_in),
        .s_axis_tdata (s_axis_tdata),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .s_axis_tlast (s_axis_tlast),
        .out_data     (ri_out_data),
        .out_valid    (ri_out_valid),
        .out_ready    (ri_out_ready),
        .busy         (busy)
    );

    for (genvar g = 0; g < NUM_ACCEL; g++) begin : g_core
        assign link_data[g]    = ri_out_data[g];
        assign link_valid[g]   = ri_out_valid[g];
        assign ri_out_ready[g] = link_ready[g];

        cnn_integration_top #(
            .FLATTEN_FIFO_DEPTH(FLATTEN_FIFO_DEPTH)
        ) u_cnn (
            .clk            (clk),
            .rst_n          (rst_n),
            .s_axis_tdata   (ri_out_data[g]),
            .s_axis_tvalid  (ri_out_valid[g]),
            .s_axis_tready  (link_ready[g]),
            .fc_out_data    (fc_out_data[g]),
            .fc_out_valid   (fc_out_valid[g]),
            .fc_out_ready   (fc_out_ready[g]),
            .quant_out_valid(),
            .line_tap_valid (),
            .win_out_valid  (),
            .conv_out_valid (),
            .conv_out_ready (),
            .conv_out_row   (),
            .conv_out_col   (),
            .conv_out_round (),
            .flat_out_ready (),
            .flat_out_valid (),
            .flat_beat_idx  (),
            .flat_img_done  ()
        );
    end

endmodule : g9_g4_dut
