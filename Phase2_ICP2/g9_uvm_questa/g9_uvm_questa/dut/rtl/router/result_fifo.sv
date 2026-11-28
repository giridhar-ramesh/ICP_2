`timescale 1ns / 1ps

module result_fifo #(
    parameter int DATA_W = 128,
    parameter int DEPTH  = 4
) (
    input logic clk,
    input logic rst_n,

    input  logic [DATA_W-1:0] in_data,
    input  logic              in_valid,
    output logic              in_ready,

    output logic [DATA_W-1:0] out_data,
    output logic              out_valid,
    input  logic              out_ready
);

  localparam int ADDR_W = (DEPTH <= 1) ? 1 : $clog2(DEPTH);
  localparam int COUNT_W = $clog2(DEPTH + 1);

  localparam logic [ADDR_W-1:0] LAST_ADDR = DEPTH - 1;

  logic [DATA_W-1:0] mem[DEPTH];

  logic [ADDR_W-1:0] wr_ptr;
  logic [ADDR_W-1:0] rd_ptr;
  logic [COUNT_W-1:0] count;

  logic write_fire;
  logic read_fire;

  assign out_valid  = (count != '0);
  assign out_data   = mem[rd_ptr];

  assign read_fire  = out_valid && out_ready;
  assign in_ready   = (count < DEPTH) || read_fire;
  assign write_fire = in_valid && in_ready;

  function automatic logic [ADDR_W-1:0] next_ptr(input logic [ADDR_W-1:0] ptr);
    if (ptr == LAST_ADDR) begin
      next_ptr = '0;
    end else begin
      next_ptr = ptr + 1'b1;
    end
  endfunction

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      wr_ptr <= '0;
      rd_ptr <= '0;
      count  <= '0;
    end else begin
      if (write_fire) begin
        mem[wr_ptr] <= in_data;
        wr_ptr <= next_ptr(wr_ptr);
      end

      if (read_fire) begin
        rd_ptr <= next_ptr(rd_ptr);
      end

      unique case ({
        write_fire, read_fire
      })
        2'b10:   count <= count + 1'b1;
        2'b01:   count <= count - 1'b1;
        default: count <= count;
      endcase
    end
  end

endmodule
