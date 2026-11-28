`timescale 1ns / 1ps

// router_top_g5
// -------------
// Grade-5 top-level IP for the CNN accelerator.
//
// External view is still the same:
//   - one AXI-Lite control interface
//   - one AXI-Stream input from DMA
//   - one AXI-Stream output to DMA
//
// Internal structure:
//   DMA input stream
//        |
//   router_input_multi
//        |
//   multiple cnn_integration_top accelerators
//        |
//   router_output_multi
//        |
//   DMA output stream
//
// Image scheduling policy:
//   image0 -> accel0
//   image1 -> accel1
//   ...
//   imageN -> accel(N % NUM_ACCEL)
//
// Output order must still be:
//   result0, result1, result2, ...

module router_top_g5 #(
    parameter int FLATTEN_FIFO_DEPTH = 512,
    parameter int MAX_PACKAGE_SIZE   = 1024,
    parameter int PKG_SIZE_W         = $clog2(MAX_PACKAGE_SIZE + 1),

    // One input image = 28 * 28 = 784 bytes.
    // DMA input stream is 32-bit, so 4 pixels per DMA beat.
    parameter int BEATS_PER_IMAGE = 196,

    // Grade-5 parallelism.
    // Start with 2. If timing/resource is okay, this can later become 4.
    parameter int NUM_ACCEL = 2
) (
    input logic aclk,
    input logic aresetn,

    // ----- AXI-Lite slave: control / status -----
    // AW: Write adress (wich adress to write to)
    input  logic [3:0] s_axi_lite_awaddr,
    input  logic       s_axi_lite_awvalid,
    output logic       s_axi_lite_awready,

    // Write channel (where the data actually gets sent over)
    input  logic [31:0] s_axi_lite_wdata,
    input  logic [ 3:0] s_axi_lite_wstrb,
    input  logic        s_axi_lite_wvalid,
    output logic        s_axi_lite_wready,

    // Write response channels (basically ACK for a write)
    output logic [1:0] s_axi_lite_bresp,
    output logic       s_axi_lite_bvalid,
    input  logic       s_axi_lite_bready,

    // Read adress channel ()
    input  logic [3:0] s_axi_lite_araddr,
    input  logic       s_axi_lite_arvalid,
    output logic       s_axi_lite_arready,

    // Write response 
    output logic [31:0] s_axi_lite_rdata,
    output logic [ 1:0] s_axi_lite_rresp,
    output logic        s_axi_lite_rvalid,
    input  logic        s_axi_lite_rready,

    // ----- AXI-Stream slave from DMA MM2S -----
    input  logic [31:0] s_axis_tdata,
    input  logic [ 3:0] s_axis_tkeep,
    input  logic        s_axis_tvalid,
    output logic        s_axis_tready,
    input  logic        s_axis_tlast,

    // ----- AXI-Stream master to DMA S2MM -----
    output logic [31:0] m_axis_tdata,
    output logic [ 3:0] m_axis_tkeep,
    output logic        m_axis_tvalid,
    input  logic        m_axis_tready,
    output logic        m_axis_tlast
);

  // ------------------------------------------------------------------
  // Internal nets
  // ------------------------------------------------------------------

  // router_input_multi -> CNN accelerators
  logic [           7:0] ri_out_data [NUM_ACCEL];
  logic                  ri_out_valid[NUM_ACCEL];
  logic                  ri_out_ready[NUM_ACCEL];

  logic                  ri_busy;

  // CNN accelerators -> router_output_multi
  logic [         127:0] fc_out_data [NUM_ACCEL];
  logic                  fc_out_valid[NUM_ACCEL];
  logic                  fc_out_ready[NUM_ACCEL];

  logic                  ro_busy;

  // AXI-Lite config / status
  logic [PKG_SIZE_W-1:0] pkg_size;
  logic                  busy;

  assign busy = ri_busy | ro_busy;

  // ------------------------------------------------------------------
  // AXI-Lite slave
  // ------------------------------------------------------------------
  // Address map:
  //   0x00 PKG_SIZE  R/W
  //   0x04 STATUS    RO, bit 0 = busy

  localparam logic [3:0] ADDR_PKG_SIZE = 4'h0;
  localparam logic [3:0] ADDR_STATUS = 4'h4;

  logic        aw_hs;
  logic        w_hs;
  logic [ 3:0] awaddr_lat;
  logic [31:0] wdata_lat;

  assign s_axi_lite_bresp   = 2'b00;
  assign s_axi_lite_rresp   = 2'b00;

  assign s_axi_lite_awready = ~aw_hs;
  assign s_axi_lite_wready  = ~w_hs;

  always_ff @(posedge aclk) begin
    if (!aresetn) begin
      aw_hs             <= 1'b0;
      w_hs              <= 1'b0;
      awaddr_lat        <= '0;
      wdata_lat         <= '0;
      s_axi_lite_bvalid <= 1'b0;
      pkg_size          <= PKG_SIZE_W'(1);
    end else begin
      if (s_axi_lite_awvalid && s_axi_lite_awready) begin
        awaddr_lat <= s_axi_lite_awaddr;
        aw_hs      <= 1'b1;
      end

      if (s_axi_lite_wvalid && s_axi_lite_wready) begin
        wdata_lat <= s_axi_lite_wdata;
        w_hs      <= 1'b1;
      end

      if (aw_hs && w_hs && !s_axi_lite_bvalid) begin
        unique case (awaddr_lat)
          ADDR_PKG_SIZE: begin
            pkg_size <= wdata_lat[PKG_SIZE_W-1:0];
          end

          default: begin
            // Ignore unmapped writes.
          end
        endcase

        aw_hs             <= 1'b0;
        w_hs              <= 1'b0;
        s_axi_lite_bvalid <= 1'b1;
      end else if (s_axi_lite_bvalid && s_axi_lite_bready) begin
        s_axi_lite_bvalid <= 1'b0;
      end
    end
  end

  always_ff @(posedge aclk) begin
    if (!aresetn) begin
      s_axi_lite_arready <= 1'b1;
      s_axi_lite_rvalid  <= 1'b0;
      s_axi_lite_rdata   <= 32'd0;
    end else begin
      if (s_axi_lite_arvalid && s_axi_lite_arready) begin
        s_axi_lite_arready <= 1'b0;
        s_axi_lite_rvalid  <= 1'b1;

        unique case (s_axi_lite_araddr)
          ADDR_PKG_SIZE: begin
            s_axi_lite_rdata <= {{(32 - PKG_SIZE_W) {1'b0}}, pkg_size};
          end

          ADDR_STATUS: begin
            s_axi_lite_rdata <= {31'd0, busy};
          end

          default: begin
            s_axi_lite_rdata <= 32'd0;
          end
        endcase
      end else if (s_axi_lite_rvalid && s_axi_lite_rready) begin
        s_axi_lite_rvalid  <= 1'b0;
        s_axi_lite_arready <= 1'b1;
      end
    end
  end

  // ------------------------------------------------------------------
  // router_input_multi
  // DMA 32-bit input stream -> multiple 8-bit CNN input streams
  // ------------------------------------------------------------------

  router_input_multi #(
      .DATA_W          (32),
      .DATA_OUT_W      (8),
      .BEATS_PER_IMAGE (BEATS_PER_IMAGE),
      .MAX_PACKAGE_SIZE(MAX_PACKAGE_SIZE),
      .PKG_SIZE_W      (PKG_SIZE_W),
      .NUM_ACCEL       (NUM_ACCEL)
  ) u_router_input (
      .clk  (aclk),
      .rst_n(aresetn),

      .pkg_size_in(pkg_size),

      .s_axis_tdata (s_axis_tdata),
      .s_axis_tvalid(s_axis_tvalid),
      .s_axis_tready(s_axis_tready),
      .s_axis_tlast (s_axis_tlast),

      .out_data (ri_out_data),
      .out_valid(ri_out_valid),
      .out_ready(ri_out_ready),

      .busy(ri_busy)
  );

  // ------------------------------------------------------------------
  // Multiple CNN accelerators
  // ------------------------------------------------------------------

  generate
    for (genvar i = 0; i < NUM_ACCEL; i++) begin : gen_cnn_accel

      cnn_integration_top #(
          .FLATTEN_FIFO_DEPTH(FLATTEN_FIFO_DEPTH)
      ) u_cnn (
          .clk  (aclk),
          .rst_n(aresetn),

          .s_axis_tdata (ri_out_data[i]),
          .s_axis_tvalid(ri_out_valid[i]),
          .s_axis_tready(ri_out_ready[i]),

          .fc_out_data (fc_out_data[i]),
          .fc_out_valid(fc_out_valid[i]),
          .fc_out_ready(fc_out_ready[i]),

          // Debug taps unused at this level.
          .quant_out_valid(),
          .line_tap_valid (),
          .win_out_valid  (),
          .conv_out_valid (),
          .conv_out_row   (),
          .conv_out_col   (),
          .conv_out_round (),
          .flat_out_ready (),
          .flat_out_valid (),
          .flat_beat_idx  (),
          .flat_img_done  ()
      );

    end
  endgenerate

  // ------------------------------------------------------------------
  // router_output_multi
  // Multiple 128-bit CNN results -> one 32-bit DMA output stream
  // ------------------------------------------------------------------

  router_output_multi #(
      .DATA_W           (32),
      .FC_W             (128),
      .BEATS_PER_IMAGE  (4),
      .MAX_PACKAGE_SIZE (MAX_PACKAGE_SIZE),
      .PKG_SIZE_W       (PKG_SIZE_W),
      .NUM_ACCEL        (NUM_ACCEL),
      .RESULT_FIFO_DEPTH(4)
  ) u_router_output (
      .clk  (aclk),
      .rst_n(aresetn),

      .pkg_size_in(pkg_size),

      .in_data (fc_out_data),
      .in_valid(fc_out_valid),
      .in_ready(fc_out_ready),

      .m_axis_tdata (m_axis_tdata),
      .m_axis_tvalid(m_axis_tvalid),
      .m_axis_tready(m_axis_tready),
      .m_axis_tlast (m_axis_tlast),

      .busy(ro_busy)
  );
  assign m_axis_tkeep = 4'hF;

endmodule
