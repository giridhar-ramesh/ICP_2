// Auto-generated first conv requant parameters
// Derived from behavioral model logic:
// effective_scale[ch] = (CONV_IN_SCALE * conv_w_scales[ch]) / CONV_OUT_SCALE
// Fixed-point approximation for RTL:
// effective_scale[ch] ~= CONV_MULTIPLIER[ch] / 2^CONV_SHIFT[ch]
// Recommended RTL usage:
// prod   = acc * CONV_MULTIPLIER[ch]
// scaled = round(prod / 2^CONV_SHIFT[ch])
// q_out  = scaled + CONV_OUT_ZERO_POINT


localparam logic [31:0] CONV_MULTIPLIER[0:31] = '{
    32'd8948780,
    32'd2360090,
    32'd6178700,
    32'd2440105,
    32'd2862197,
    32'd5152624,
    32'd3285358,
    32'd2441643,
    32'd2161483,
    32'd3271935,
    32'd11732348,
    32'd2032778,
    32'd3781269,
    32'd2662144,
    32'd3541347,
    32'd6098405,
    32'd2888931,
    32'd5745535,
    32'd9222175,
    32'd4936463,
    32'd3235157,
    32'd5151691,
    32'd7818933,
    32'd7546625,
    32'd766422,
    32'd1187551,
    32'd2187736,
    32'd6575123,
    32'd2741185,
    32'd6745255,
    32'd5354587,
    32'd2146882
};

localparam logic [7:0] CONV_SHIFT[0:31] = '{
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31,
    8'd31
};
