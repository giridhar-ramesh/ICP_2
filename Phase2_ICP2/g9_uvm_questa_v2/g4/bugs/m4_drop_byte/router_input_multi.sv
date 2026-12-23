`timescale 1ns / 1ps

module router_input_multi #(
    parameter int DATA_W           = 32,
    parameter int DATA_OUT_W       = 8,
    parameter int BYTES_PER_BEAT   = DATA_W / DATA_OUT_W,
    parameter int BEATS_PER_IMAGE  = 196,
    parameter int MAX_PACKAGE_SIZE = 1024,
    parameter int PKG_SIZE_W       = $clog2(MAX_PACKAGE_SIZE + 1),
    parameter int NUM_ACCEL        = 2
) (
    input logic clk,
    input logic rst_n,

    input logic [PKG_SIZE_W-1:0] pkg_size_in,

    input  logic [DATA_W-1:0] s_axis_tdata,
    input  logic              s_axis_tvalid,
    output logic              s_axis_tready,
    input  logic              s_axis_tlast,

    output logic [DATA_OUT_W-1:0] out_data [NUM_ACCEL],
    output logic                  out_valid[NUM_ACCEL],
    input  logic                  out_ready[NUM_ACCEL],

    output logic busy
);

  typedef enum logic [0:0] {
    S_IDLE,
    S_STREAMING
  } state_e;

  state_e state, state_n;

  localparam int BEAT_CNT_W = (BEATS_PER_IMAGE <= 1) ? 1 : $clog2(BEATS_PER_IMAGE);
  localparam int BYTE_IDX_W = (BYTES_PER_BEAT <= 1) ? 1 : $clog2(BYTES_PER_BEAT);
  localparam int ACCEL_IDX_W = (NUM_ACCEL <= 1) ? 1 : $clog2(NUM_ACCEL);

  logic [ BEAT_CNT_W-1:0] beat_cnt;
  logic [ BYTE_IDX_W-1:0] byte_idx;
  logic [ACCEL_IDX_W-1:0] target_accel;

  logic [     DATA_W-1:0] data_reg;
  logic                   data_reg_valid;

  logic [ PKG_SIZE_W-1:0] image_cnt;
  logic [ PKG_SIZE_W-1:0] pkg_size_latched;

  logic [ DATA_OUT_W-1:0] current_byte;

  logic                   dma_beat_fire;
  logic                   out_byte_fire;

  logic                   selected_ready;
  logic                   data_reg_will_be_empty;

  logic                   last_byte_of_dma_beat;
  logic                   last_dma_beat_of_image;
  logic                   last_image;
  logic                   last_byte_of_image;

  // One DMA beat is accepted when both valid and ready are high.
  assign dma_beat_fire          = s_axis_tvalid && s_axis_tready;

  // Only the selected accelerator receives the current image.
  assign selected_ready         = out_ready[target_accel];

  assign out_byte_fire          = data_reg_valid && (state == S_STREAMING) && selected_ready;

  assign last_byte_of_dma_beat  = (byte_idx == BYTE_IDX_W'(BYTES_PER_BEAT - 1));
  assign last_dma_beat_of_image = (beat_cnt == BEAT_CNT_W'(BEATS_PER_IMAGE - 1));
  assign last_image             = (image_cnt == pkg_size_latched - 1);
  assign last_byte_of_image     = last_byte_of_dma_beat && last_dma_beat_of_image;

  // We can accept a new 32-bit DMA beat when the current one is empty or just finished.
  assign data_reg_will_be_empty = !data_reg_valid || (out_byte_fire && last_byte_of_dma_beat);

  assign s_axis_tready          = (state == S_STREAMING) && data_reg_will_be_empty;

  assign busy                   = (state != S_IDLE);

  // Select one byte from the current 32-bit DMA word.
  assign current_byte           = data_reg[byte_idx*DATA_OUT_W+:DATA_OUT_W];

  always_comb begin
    for (int i = 0; i < NUM_ACCEL; i++) begin
      out_data[i]  = current_byte;
      out_valid[i] = 1'b0;
    end

    if (state == S_STREAMING && data_reg_valid) begin
      out_valid[target_accel] = 1'b1;
    end
  end

  always_comb begin
    state_n = state;

    unique case (state)
      S_IDLE: begin
        if (s_axis_tvalid && (pkg_size_in != '0)) begin
          state_n = S_STREAMING;
        end
      end

      S_STREAMING: begin
        if (out_byte_fire && last_byte_of_image && last_image) begin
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
      beat_cnt         <= '0;
      byte_idx         <= '0;
      target_accel     <= '0;
      data_reg         <= '0;
      data_reg_valid   <= 1'b0;
      image_cnt        <= '0;
      pkg_size_latched <= '0;
    end else begin
      state <= state_n;

      // Start of a new package.
      if (state == S_IDLE && state_n == S_STREAMING) begin
        beat_cnt         <= '0;
        byte_idx         <= '0;
        target_accel     <= '0;
        image_cnt        <= '0;
        pkg_size_latched <= pkg_size_in;
      end

      // Store one 32-bit DMA beat, then send it out as four 8-bit pixels.
      if (dma_beat_fire) begin
        data_reg       <= s_axis_tdata;
        data_reg_valid <= 1'b1;
      end else if (out_byte_fire && last_byte_of_dma_beat) begin
        data_reg_valid <= 1'b0;
      end

      if (state == S_STREAMING && out_byte_fire) begin
        if (last_byte_of_dma_beat) begin
          byte_idx <= '0;

          if (last_dma_beat_of_image) begin
            beat_cnt <= '0;

            if (last_image) begin
              image_cnt    <= '0;
              target_accel <= '0;
            end else begin
              image_cnt <= image_cnt + 1'b1;

              // Round-robin image assignment:
              // image0 -> accel0, image1 -> accel1, ...
              if (target_accel == ACCEL_IDX_W'(NUM_ACCEL - 1)) begin
                target_accel <= '0;
              end else begin
                target_accel <= target_accel + 1'b1;
              end
            end
          end else begin
            beat_cnt <= beat_cnt + 1'b1;
          end
        end else begin
          // MUTANT M4: drops one byte per package (byte 2 of beat 10 of the first image)
          if (image_cnt == '0 && beat_cnt == BEAT_CNT_W'(10) && byte_idx == BYTE_IDX_W'(1))
            byte_idx <= byte_idx + 2'd2;
          else
            byte_idx <= byte_idx + 1'b1;
        end
      end
    end
  end

endmodule
