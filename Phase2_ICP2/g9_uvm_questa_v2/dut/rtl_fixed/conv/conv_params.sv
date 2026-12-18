`timescale 1ns / 1ps

import conv_pkg::*;

module conv_params (
    input logic round_sel,

    output kernel_vec16_t kernels_16,
    output bias_vec16_t   biases_16,
    output mult_vec16_t   multipliers_16,
    output shift_vec16_t  shifts_16
);

  `include "conv_weight_data.svh"
  `include "conv_quant_data.svh"

  integer i;
  integer base_idx;

  // round_sel = 0 -> output channels 0~15
  // round_sel = 1 -> output channels 16~31
  always_comb begin
    base_idx = (round_sel == 1'b0) ? 0 : PAR_CH;

    for (i = 0; i < PAR_CH; i = i + 1) begin
      kernels_16[i]     = ALL_WEIGHTS[base_idx+i];
      biases_16[i]      = ALL_BIAS[base_idx+i];

      multipliers_16[i] = CONV_MULTIPLIER[base_idx+i];
      shifts_16[i]      = CONV_SHIFT[base_idx+i];
    end
  end

endmodule
