`timescale 1ns / 1ps


module flatten_input_handler #(
    parameter int LANES      = 16,
    parameter int FIFO_DEPTH = 32,
    parameter int FIFO_CW    = $clog2(FIFO_DEPTH + 1)
) (
    input logic clk,
    input logic rst_n,

    // Upstream (from maxpool)
    input  logic [LANES*8-1:0] in_data,
    input  logic               in_valid,
    output logic               in_ready,

    // To FIFO
    output logic               fifo_push,
    output logic [LANES*8-1:0] fifo_push_data,
    input  logic [FIFO_CW-1:0] fifo_count
);

  // Hold ready while FIFO has at least 2 free slots. The "-2" margin
  // mirrors mp_output_handler's downstream_stall-logic and gives a safe
  // buffer if any pipeline registers are inserted later.
  assign in_ready       = (fifo_count <= FIFO_DEPTH - 2);
  assign fifo_push      = in_valid && in_ready;
  assign fifo_push_data = in_data;

endmodule
