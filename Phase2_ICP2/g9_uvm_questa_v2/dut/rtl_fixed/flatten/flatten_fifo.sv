`timescale 1ns / 1ps


module flatten_fifo #(
    parameter int LANES      = 16,
    parameter int FIFO_DEPTH = 32,
    parameter int FIFO_PW    = $clog2(FIFO_DEPTH),
    parameter int FIFO_CW    = $clog2(FIFO_DEPTH + 1)
) (
    input logic clk,
    input logic rst_n,

    // Write side
    input logic               push,
    input logic [LANES*8-1:0] push_data,

    // Read side
    input  logic               pop,
    output logic [LANES*8-1:0] pop_data,

    // Status
    output logic               empty,
    output logic               full,
    output logic [FIFO_CW-1:0] count
);

  logic [LANES*8-1:0] mem[0:FIFO_DEPTH-1];  // Actual que memory
  logic [FIFO_PW-1:0] wr_ptr, rd_ptr;  // pointers to where read/writes should happen

  assign empty = (count == 0);
  assign full = (count == FIFO_DEPTH);
  assign pop_data = (count == 0) ? '0 : mem[rd_ptr];      // Allways passing data, output handler chooses when data is popped 

  // FIX B-02 (Group 9, 18 Dec): a push into a full FIFO is dropped by the
  // logic below. That must never happen; flag it in simulation instead of
  // losing the word silently.
  // synthesis translate_off
  always @(posedge clk)
    if (rst_n && push && full)
      $error("flatten_fifo: push while full, word lost (count = %0d)", count);
  // synthesis translate_on

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      wr_ptr <= '0;
      rd_ptr <= '0;
      count  <= '0;
    end else begin
      if (push && !full) begin
        mem[wr_ptr] <= push_data;  // Write data att wr_ptr
        wr_ptr <= (wr_ptr == FIFO_DEPTH-1) ? '0 : wr_ptr + 1'b1;    // Increment pointer if not at end. If at end wrap to 0
      end
      if (pop && !empty) begin
        rd_ptr <= (rd_ptr == FIFO_DEPTH-1) ? '0 : rd_ptr + 1'b1;    // Increment pointer if not at end. If at end wrap to 0
      end
      case ({
        push && !full, pop && !empty
      })
        2'b10:   count <= count + 1'b1;
        2'b01:   count <= count - 1'b1;
        default: ;
      endcase
    end
  end

endmodule
