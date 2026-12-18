`timescale 1ns / 1ps

import conv_pkg::*;

module conv_ctrl #(
    parameter int ENGINE_LAT = 4
) (
    input logic clk,
    input logic rst_n,

    // input from window generator
    input  logic    in_valid,
    output logic    in_ready,
    input  window_t in_window,
    input  logic [4:0] in_row,
    input  logic [4:0] in_col,

    // output to conv engine / conv weights
    output logic    engine_in_valid,
    output window_t engine_window,
    output logic    round_sel,
    output logic    engine_enable,

    // metadata aligned with conv_engine output
    output logic       out_valid,
    input  logic       out_ready,  // Ready check from maxpool
    output logic [4:0] out_row,
    output logic [4:0] out_col,
    output logic       out_round
);

  typedef enum logic {
    S_IDLE,
    S_ROUND1
  } state_t;

  state_t state, state_n;

  window_t       window_reg;
  logic    [4:0] row_reg;
  logic    [4:0] col_reg;

  // metadata pipeline
  logic          valid_pipe [0:ENGINE_LAT-1];
  logic    [4:0] row_pipe   [0:ENGINE_LAT-1];
  logic    [4:0] col_pipe   [0:ENGINE_LAT-1];
  logic          round_pipe [0:ENGINE_LAT-1];

  // Stalling/backpressure signals
  logic          stall;
  assign stall = out_valid && !out_ready;
  assign engine_enable = !stall;


  // sequential logic
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state   <= S_IDLE;
      row_reg <= '0;
      col_reg <= '0;

      for (int i = 0; i < ENGINE_LAT; i++) begin
        valid_pipe[i] <= 1'b0;
        row_pipe[i]   <= '0;
        col_pipe[i]   <= '0;
        round_pipe[i] <= 1'b0;
      end
    end else if (!stall) begin  // If not stalling
      state <= state_n;

      // store the new window when input handshake succeeds
      if (state == S_IDLE && in_valid && in_ready) begin
        window_reg <= in_window;
        row_reg    <= in_row;
        col_reg    <= in_col;
      end

      // metadata pipeline stage 0
      valid_pipe[0] <= engine_in_valid;

      if (engine_in_valid) begin
        if (state == S_IDLE) begin
          row_pipe[0]   <= in_row;
          col_pipe[0]   <= in_col;
          round_pipe[0] <= 1'b0;
        end else begin
          row_pipe[0]   <= row_reg;
          col_pipe[0]   <= col_reg;
          round_pipe[0] <= 1'b1;
        end
      end else begin
        row_pipe[0]   <= '0;
        col_pipe[0]   <= '0;
        round_pipe[0] <= 1'b0;
      end

      // shift metadata pipeline
      for (int i = 1; i < ENGINE_LAT; i++) begin
        valid_pipe[i] <= valid_pipe[i-1];
        row_pipe[i]   <= row_pipe[i-1];
        col_pipe[i]   <= col_pipe[i-1];
        round_pipe[i] <= round_pipe[i-1];
      end
    end
  end


  // combinational control logic
  always_comb begin
    engine_in_valid = 1'b0;
    round_sel       = 1'b0;
    state_n         = state;
    engine_window   = window_reg;
    in_ready        = 1'b0;

    if (stall) begin
      in_ready = 1'b0;
      engine_in_valid = 1'b0;
      state_n = state;  //same state
    end else if (state == S_IDLE) begin
      in_ready = 1'b1;

      if (in_valid) begin
        engine_window   = in_window;
        round_sel       = 1'b0;
        engine_in_valid = 1'b1;
        state_n         = S_ROUND1;
      end
    end else if (state == S_ROUND1) begin
      in_ready        = 1'b0;
      engine_window   = window_reg;
      round_sel       = 1'b1;
      engine_in_valid = 1'b1;
      state_n         = S_IDLE;
    end else begin
      state_n = S_IDLE;
    end
  end


  // aligned output metadata
  assign out_valid = valid_pipe[ENGINE_LAT-1];
  assign out_row   = row_pipe[ENGINE_LAT-1];
  assign out_col   = col_pipe[ENGINE_LAT-1];
  assign out_round = round_pipe[ENGINE_LAT-1];

endmodule
