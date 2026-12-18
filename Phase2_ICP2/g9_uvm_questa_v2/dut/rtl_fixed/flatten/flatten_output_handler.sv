`timescale 1ns / 1ps


module flatten_output_handler #(
    parameter int H_OUT   = 13,
    parameter int W_OUT   = 13,
    parameter int N_GRP   = 2,
    parameter int LANES   = 16,
    parameter int OUT_CNT = H_OUT * W_OUT * N_GRP,
    parameter int OCNT_W  = $clog2(OUT_CNT)
) (
    input logic clk,
    input logic rst_n,

    // From FIFO
    input  logic               fifo_empty,
    input  logic [LANES*8-1:0] fifo_pop_data,
    output logic               fifo_pop,

    // Downstream (to FC)
    output logic [LANES*8-1:0] out_data,
    output logic               out_valid,
    input  logic               out_ready,

    // Frame-boundary pulses (not used by FC, kept because im a hoarder)
    output logic frame_start,
    output logic img_done,

    // Beat index (0..OUT_CNT-1), valid when out_valid is high
    output logic [OCNT_W-1:0] beat_idx
);

  logic beat_accepted;

  assign out_valid = !fifo_empty;
  assign out_data = fifo_pop_data;
  assign fifo_pop = out_valid && out_ready;
  assign beat_accepted = fifo_pop;

  // Combinational start/stop flags to make go high on the correct beat
  assign frame_start = (out_valid && out_ready) && (beat_idx == 0); // if first beat AND ready-valid
  assign img_done = (out_valid && out_ready) && (beat_idx == OUT_CNT-1); // if last beat AND ready-valid

  // beat_idx counts accepted beats within the current frame
  // It is the index of the next beat to be transfered
  // out_valid && out_ready, that beat is accepted and beat_idx is incremented
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      beat_idx <= '0;
      // frame_start <= 1'b0;
      // img_done    <= 1'b0;
    end else begin
      // frame_start <= 1'b0;
      // img_done    <= 1'b0;
      if (beat_accepted) begin
        if (beat_idx == 0) begin
          // frame_start <= 1'b1;
        end
        if (beat_idx == OUT_CNT - 1) begin
          // img_done <= 1'b1;
          beat_idx <= '0;
        end else begin
          beat_idx <= beat_idx + 1'b1;
        end
      end
    end
  end

endmodule
