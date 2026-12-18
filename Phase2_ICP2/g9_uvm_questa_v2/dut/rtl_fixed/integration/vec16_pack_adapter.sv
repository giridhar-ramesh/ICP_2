`timescale 1ns / 1ps

import conv_pkg::*;

module vec16_pack_adapter (
    input  out_vec16_t    out_feature_16,
    output logic [127:0]  packed_data
);

  genvar i;
  generate
    for (i = 0; i < PAR_CH; i = i + 1) begin : g_pack_lane
      assign packed_data[i*8+:8] = out_feature_16[i];
    end
  endgenerate

endmodule
