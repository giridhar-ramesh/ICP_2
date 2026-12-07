`timescale 1ns / 1ps

module quant_adapter (
    input  logic              clk,
    input  logic              rst_n,
    input  logic        [7:0] in_pixel_u8,
    input  logic              in_valid,
    output logic              in_ready,
    output logic signed [7:0] out_pixel_s8,
    output logic              out_valid,
    input  logic              out_ready,
    input  logic              in_img_done,
    input  logic        [9:0] in_addr,
    output logic        [9:0] out_addr,
    output logic              out_img_done
);

  logic signed [7:0] register_pixel_s8;
  logic [9:0] register_addr;
  logic register_img_done;
  logic register_valid;
  assign in_ready = !register_valid || out_ready;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      register_pixel_s8 <= 0;
      register_addr <= 0;
      register_img_done <= 0;
      register_valid <= 0;
    end else begin
      if (in_valid && in_ready) begin
        register_pixel_s8 <= {
          ~in_pixel_u8[7], in_pixel_u8[6:0]
        };  // Quantization: unsigned to signed
        register_addr <= in_addr;
        register_img_done <= in_img_done;
        register_valid <= 1;  // Mark as valid when new data is loaded
      end else if (register_valid && out_ready) begin
        register_valid <= 0;  // Clear valid after data is consumed
      end
    end
  end


  assign out_pixel_s8 = register_pixel_s8;
  assign out_addr = register_addr;
  assign out_valid = register_valid;
  assign out_img_done = register_img_done;

endmodule
