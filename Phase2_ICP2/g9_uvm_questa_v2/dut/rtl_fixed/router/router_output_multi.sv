`timescale 1ns / 1ps

module router_output_multi #(
    parameter int DATA_W            = 32,
    parameter int FC_W              = 128,
    parameter int BEATS_PER_IMAGE   = 4,
    parameter int MAX_PACKAGE_SIZE  = 1024,
    parameter int PKG_SIZE_W        = $clog2(MAX_PACKAGE_SIZE + 1),
    parameter int NUM_ACCEL         = 2,
    parameter int RESULT_FIFO_DEPTH = 4
) (
    input logic clk,
    input logic rst_n,

    input logic [PKG_SIZE_W-1:0] pkg_size_in,

    input  logic [FC_W-1:0] in_data [NUM_ACCEL],
    input  logic            in_valid[NUM_ACCEL],
    output logic            in_ready[NUM_ACCEL],

    output logic [DATA_W-1:0] m_axis_tdata,
    output logic              m_axis_tvalid,
    input  logic              m_axis_tready,
    output logic              m_axis_tlast,

    output logic busy
);

  typedef enum logic [0:0] {
    S_IDLE,
    S_STREAMING
  } state_e;

  state_e state, state_n;

  localparam int BEAT_IDX_W = (BEATS_PER_IMAGE <= 1) ? 1 : $clog2(BEATS_PER_IMAGE);
  localparam int ACCEL_IDX_W = (NUM_ACCEL <= 1) ? 1 : $clog2(NUM_ACCEL);

  localparam logic [BEAT_IDX_W-1:0] LAST_BEAT_IDX = BEATS_PER_IMAGE - 1;
  localparam logic [ACCEL_IDX_W-1:0] LAST_ACCEL_IDX = NUM_ACCEL - 1;

  logic [       FC_W-1:0] fifo_out_data         [NUM_ACCEL];
  logic                   fifo_in_valid         [NUM_ACCEL];
  logic                   fifo_in_ready         [NUM_ACCEL];
  logic                   fifo_out_valid        [NUM_ACCEL];
  logic                   fifo_out_ready        [NUM_ACCEL];

  logic [       FC_W-1:0] data_reg;

  logic [ BEAT_IDX_W-1:0] beat_idx;
  logic [ACCEL_IDX_W-1:0] expected_accel;

  logic [ PKG_SIZE_W-1:0] image_count;
  logic [ PKG_SIZE_W-1:0] pkg_size_latched;

  logic                   package_active;
  logic                   accept_enable;

  logic                   out_beat_fire;
  logic                   last_beat_of_image;
  logic                   last_image;
  logic                   last_beat_of_transfer;

  logic                   load_next_result;
  logic                   any_input_fire;
  logic                   any_fifo_valid;

  assign accept_enable = package_active || (pkg_size_in != '0);

  generate
    for (genvar i = 0; i < NUM_ACCEL; i++) begin : gen_result_fifo

      assign fifo_in_valid[i] = in_valid[i] && accept_enable;
      assign in_ready[i]      = fifo_in_ready[i] && accept_enable;

      result_fifo #(
          .DATA_W(FC_W),
          .DEPTH (RESULT_FIFO_DEPTH)
      ) u_result_fifo (
          .clk  (clk),
          .rst_n(rst_n),

          .in_data (in_data[i]),
          .in_valid(fifo_in_valid[i]),
          .in_ready(fifo_in_ready[i]),

          .out_data (fifo_out_data[i]),
          .out_valid(fifo_out_valid[i]),
          .out_ready(fifo_out_ready[i])
      );

    end
  endgenerate

  assign out_beat_fire = m_axis_tvalid && m_axis_tready;

  assign last_beat_of_image = (beat_idx == LAST_BEAT_IDX);
  assign last_image = package_active && (image_count == pkg_size_latched - 1);

  assign last_beat_of_transfer = last_beat_of_image && last_image;

  // One 128-bit result is sent to DMA as four 32-bit beats.
  assign m_axis_tdata = data_reg[beat_idx*DATA_W+:DATA_W];

  assign m_axis_tvalid = (state == S_STREAMING);
  assign m_axis_tlast = (state == S_STREAMING) && last_beat_of_transfer;

  // Only read from the FIFO of the image that should be output next.
  assign load_next_result = (state == S_IDLE) && package_active && fifo_out_valid[expected_accel];

  always_comb begin
    for (int i = 0; i < NUM_ACCEL; i++) begin
      fifo_out_ready[i] = 1'b0;
    end

    if (load_next_result) begin
      fifo_out_ready[expected_accel] = 1'b1;
    end
  end

  always_comb begin
    any_input_fire = 1'b0;
    any_fifo_valid = 1'b0;

    for (int i = 0; i < NUM_ACCEL; i++) begin
      if (in_valid[i] && in_ready[i]) begin
        any_input_fire = 1'b1;
      end

      if (fifo_out_valid[i]) begin
        any_fifo_valid = 1'b1;
      end
    end
  end

  always_comb begin
    state_n = state;

    unique case (state)
      S_IDLE: begin
        if (load_next_result) begin
          state_n = S_STREAMING;
        end
      end

      S_STREAMING: begin
        if (out_beat_fire && last_beat_of_image) begin
          state_n = S_IDLE;
        end
      end

      default: begin
        state_n = S_IDLE;
      end
    endcase
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state            <= S_IDLE;
      data_reg         <= '0;
      beat_idx         <= '0;
      expected_accel   <= '0;
      image_count      <= '0;
      pkg_size_latched <= '0;
      package_active   <= 1'b0;
    end else begin
      state <= state_n;

      // Latch package size when the first result of this package arrives.
      if (!package_active && any_input_fire) begin
        package_active   <= 1'b1;
        pkg_size_latched <= pkg_size_in;
        image_count      <= '0;
        expected_accel   <= '0;
        beat_idx         <= '0;
      end

      // Load the next result in original image order.
      if (load_next_result) begin
        data_reg <= fifo_out_data[expected_accel];
        beat_idx <= '0;
      end

      // Send one 32-bit beat to DMA.
      if (state == S_STREAMING && out_beat_fire) begin
        if (last_beat_of_image) begin
          beat_idx <= '0;

          if (last_image) begin
            image_count    <= '0;
            expected_accel <= '0;
            package_active <= 1'b0;
          end else begin
            image_count <= image_count + 1'b1;

            // Keep result order: image0, image1, image2, ...
            if (expected_accel == LAST_ACCEL_IDX) begin
              expected_accel <= '0;
            end else begin
              expected_accel <= expected_accel + 1'b1;
            end
          end
        end else begin
          beat_idx <= beat_idx + 1'b1;
        end
      end
    end
  end

  assign busy = package_active || (state != S_IDLE) || any_fifo_valid || any_input_fire;

endmodule
