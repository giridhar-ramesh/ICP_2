`timescale 1ns / 1ps

import conv_pkg::*;

module conv_engine_16ch (
    input  logic          clk,
    input  logic          rst_n,
    input  logic          in_valid,
    input  window_t       in_window,
    input  kernel_vec16_t kernels_16,
    input  bias_vec16_t   biases_16,
    input  mult_vec16_t   multipliers_16,
    input  shift_vec16_t  shifts_16,
    output logic          out_valid,
    output out_vec16_t    out_feature_16,
    input  logic          enable
);

  // Stage 1 multiply array (Forced to use DSP)
  (* use_dsp = "yes" *)logic signed  [15:0] products_s1    [0:PAR_CH-1][0:NUM_TAPS-1];
  bias_vec16_t         biases_s1;
  mult_vec16_t         multipliers_s1;
  shift_vec16_t        shifts_s1;
  logic                valid_s1;

  // Stage 1 register
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_s1 <= 1'b0;
    end else if (enable) begin
      valid_s1 <= in_valid;

      for (int ch = 0; ch < PAR_CH; ch++) begin
        for (int tap = 0; tap < NUM_TAPS; tap++) begin
          products_s1[ch][tap] <= (in_window[tap] - CONV_IN_ZERO_POINT) * kernels_16[ch][tap];
        end
      end

      biases_s1      <= biases_16;
      multipliers_s1 <= multipliers_16;
      shifts_s1      <= shifts_16;
    end
  end

  // Stage 2 adder tree
  acc_t         l1             [0:PAR_CH-1] [0:4];
  acc_t         l2             [0:PAR_CH-1] [0:2];
  acc_t         l3             [0:PAR_CH-1] [0:1];
  acc_t         sum_16         [0:PAR_CH-1];
  acc_t         biased_comb    [0:PAR_CH-1];
  acc_t         biased_s2      [0:PAR_CH-1];
  mult_vec16_t  multipliers_s2;
  shift_vec16_t shifts_s2;
  logic         valid_s2;

  always_comb begin
    for (int ch = 0; ch < PAR_CH; ch++) begin
      l1[ch][0]  = products_s1[ch][0] + products_s1[ch][1];
      l1[ch][1]  = products_s1[ch][2] + products_s1[ch][3];
      l1[ch][2]  = products_s1[ch][4] + products_s1[ch][5];
      l1[ch][3]  = products_s1[ch][6] + products_s1[ch][7];
      l1[ch][4]  = products_s1[ch][8];

      l2[ch][0]  = l1[ch][0] + l1[ch][1];
      l2[ch][1]  = l1[ch][2] + l1[ch][3];
      l2[ch][2]  = l1[ch][4];

      l3[ch][0]  = l2[ch][0] + l2[ch][1];
      l3[ch][1]  = l2[ch][2];

      sum_16[ch] = l3[ch][0] + l3[ch][1];
    end
  end

  // Stage 2 add bias
  always_comb begin
    for (int ch = 0; ch < PAR_CH; ch++) begin
      biased_comb[ch] = sum_16[ch] + biases_s1[ch];
    end
  end

  // Stage 2 register
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_s2 <= 1'b0;
    end else if (enable) begin  // Also check if ctrl has set enable
      valid_s2 <= valid_s1;

      for (int ch = 0; ch < PAR_CH; ch++) begin
        biased_s2[ch] <= biased_comb[ch];
      end

      multipliers_s2 <= multipliers_s1;
      shifts_s2      <= shifts_s1;
    end
  end

  // Stage 3 requant multiply (16 mults total — mapped to LUTs to conserve DSP slices)
  logic signed  [63:0] prod      [0:PAR_CH-1];
  logic signed  [63:0] prod_s3   [0:PAR_CH-1];
  shift_vec16_t        shifts_s3;
  logic                valid_s3;

  always_comb begin
    for (int ch = 0; ch < PAR_CH; ch++) begin
      prod[ch] = $signed(biased_s2[ch]) * $signed(multipliers_s2[ch]);
    end
  end

  // Stage 3 register
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_s3 <= 1'b0;
    end else if (enable) begin  // Also check if ctrl has set enable
      valid_s3 <= valid_s2;

      for (int ch = 0; ch < PAR_CH; ch++) begin
        prod_s3[ch] <= prod[ch];
      end

      shifts_s3 <= shifts_s2;
    end
  end

  // Stage 4 rounding and arithmetic shift
  acc_t q_16       [0:PAR_CH-1];
  acc_t scaled_16  [0:PAR_CH-1];
  out_t out_clamped[0:PAR_CH-1];
  out_t out_relu   [0:PAR_CH-1];
  logic valid_s4;

  always_comb begin
    for (int ch = 0; ch < PAR_CH; ch++) begin
      if (prod_s3[ch] >= 0)
        scaled_16[ch] = (prod_s3[ch] + (64'sd1 <<< (shifts_s3[ch] - 1))) >>> shifts_s3[ch];
      else scaled_16[ch] = (prod_s3[ch] - (64'sd1 <<< (shifts_s3[ch] - 1))) >>> shifts_s3[ch];
    end
  end

  // Stage 4 add output zero point
  always_comb begin
    for (int ch = 0; ch < PAR_CH; ch++) begin
      q_16[ch] = scaled_16[ch] + CONV_OUT_ZERO_POINT;
    end
  end

  // Stage 4 clamp to int8
  always_comb begin
    for (int ch = 0; ch < PAR_CH; ch++) begin
      if ($signed(q_16[ch]) > 32'sd127) out_clamped[ch] = 8'sh7f;
      else if ($signed(q_16[ch]) < -32'sd128) out_clamped[ch] = 8'sh80;
      else out_clamped[ch] = out_t'(q_16[ch]);
    end
  end

  // Stage 4 explicit ReLU in quantized domain
  always_comb begin
    for (int ch = 0; ch < PAR_CH; ch++) begin
      if ($signed(out_clamped[ch]) < $signed(out_t'(CONV_OUT_ZERO_POINT)))
        out_relu[ch] = out_t'(CONV_OUT_ZERO_POINT);
      else out_relu[ch] = out_clamped[ch];
    end
  end

  // Stage 4 output register
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_s4 <= 1'b0;
      for (int ch = 0; ch < PAR_CH; ch++) begin
        out_feature_16[ch] <= '0;
      end
    end else if (enable) begin  // Also check if ctrl has set enable
      valid_s4 <= valid_s3;
      for (int ch = 0; ch < PAR_CH; ch++) begin
        out_feature_16[ch] <= out_relu[ch];
      end
    end
  end

  assign out_valid = valid_s4;

endmodule
