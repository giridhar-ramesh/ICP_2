`timescale 1ns / 1ps

// =============================================================================
// mp_output_handler.sv  (16-channel parallel version)
//
// 128-bit wide output FIFO + valid/ready + img_done.
// Output beats per frame = H_OUT * W_OUT * N_GRP = 13 * 13 * 2 = 338.
// =============================================================================

module mp_output_handler #(
    parameter int H_OUT      = 13,
    parameter int W_OUT      = 13,
    parameter int N_GRP      = 2,
    parameter int LANES      = 16,
    parameter int FIFO_DEPTH = 8,
    parameter int GRP_W      = $clog2(N_GRP)
) (
    input logic clk,
    input logic rst_n,

    // From max unit
    input logic               emit,
    input logic [LANES*8-1:0] max_val,
    input logic [  GRP_W-1:0] max_grp,  // not used here, kept for symmetry/debug

    // External output
    output logic [LANES*8-1:0] out_data,
    output logic               out_valid,
    input  logic               out_ready,

    // Back-pressure
    output logic downstream_stall,

    // Frame-done pulse
    output logic img_done
);

  localparam int OUT_CNT = H_OUT * W_OUT * N_GRP;
  localparam int OCNT_W = $clog2(OUT_CNT + 1);
  localparam int FIFO_PW = $clog2(FIFO_DEPTH);
  localparam int FIFO_CW = $clog2(FIFO_DEPTH + 1);

  // ---------------- FIFO ----------------
  logic [LANES*8-1:0] mem[0:FIFO_DEPTH-1];
  logic [FIFO_PW-1:0] wr_ptr, rd_ptr;
  logic [FIFO_CW-1:0] count;

  logic push, pop;
  assign push = emit;
  assign pop = out_valid && out_ready;

  assign out_valid = (count != 0);
  assign out_data = (count == 0) ? '0 : mem[rd_ptr];

  // Assert stall 2 slots before full to absorb 2-cycle pipeline latency
  assign downstream_stall = (count >= FIFO_DEPTH - 2);

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      wr_ptr <= '0;
      rd_ptr <= '0;
      count  <= '0;
    end else begin
      if (push) begin
        mem[wr_ptr] <= max_val;
        wr_ptr <= (wr_ptr == FIFO_DEPTH - 1) ? '0 : wr_ptr + 1'b1;
      end
      if (pop) begin
        rd_ptr <= (rd_ptr == FIFO_DEPTH - 1) ? '0 : rd_ptr + 1'b1;
      end
      case ({
        push, pop
      })
        2'b10:   count <= count + 1'b1;
        2'b01:   count <= count - 1'b1;
        default: ;
      endcase
    end
  end

  // ---------------- img_done ----------------
  logic [OCNT_W-1:0] out_cnt;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      out_cnt  <= '0;
      img_done <= 1'b0;
    end else begin
      img_done <= 1'b0;
      if (pop) begin
        if (out_cnt == OUT_CNT - 1) begin
          out_cnt  <= '0;
          img_done <= 1'b1;
        end else begin
          out_cnt <= out_cnt + 1'b1;
        end
      end
    end
  end

endmodule
