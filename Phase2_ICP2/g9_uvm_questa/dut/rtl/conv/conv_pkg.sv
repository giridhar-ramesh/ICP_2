`timescale 1ns / 1ps

package conv_pkg;

  // Layer specification
  localparam int IMG_H = 28;
  localparam int IMG_W = 28;
  localparam int KERNEL_H = 3;
  localparam int KERNEL_W = 3;
  localparam int OUT_H = 26;
  localparam int OUT_W = 26;
  localparam int OUT_CH = 32;
  localparam int PAR_CH = 16;
  localparam int NUM_ROUNDS = 2;
  localparam int NUM_TAPS = 9;
  localparam int CONV_IN_ZERO_POINT = -128;
  localparam int CONV_OUT_ZERO_POINT = -128;
  // Data width
  localparam int ACT_W = 8;
  localparam int WGT_W = 8;
  localparam int BIAS_W = 32;
  localparam int ACC_W = 32;
  localparam int OUT_W_Q = 8;

  // Basic data types
  typedef logic signed [ACT_W-1:0] act_t;
  typedef logic signed [WGT_W-1:0] wgt_t;
  typedef logic signed [BIAS_W-1:0] bias_t;
  typedef logic signed [ACC_W-1:0] acc_t;
  typedef logic signed [OUT_W_Q-1:0] out_t;

  // Structured types
  typedef act_t window_t[0:NUM_TAPS-1];
  typedef wgt_t kernel_t[0:NUM_TAPS-1];
  typedef out_t out_vec16_t[0:PAR_CH-1];
  typedef kernel_t kernel_vec16_t[0:PAR_CH-1];
  typedef bias_t bias_vec16_t[0:PAR_CH-1];
  typedef logic [31:0] mult_t;
  typedef logic [7:0] shift_t;
  typedef mult_t mult_vec16_t[0:PAR_CH-1];
  typedef shift_t shift_vec16_t[0:PAR_CH-1];

endpackage
