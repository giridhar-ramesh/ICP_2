`timescale 1ns / 1ps

module input_interface (
    input logic clk,
    input logic rst_n,

    // AXI-Stream input side
    input  logic [7:0] s_axis_tdata,
    input  logic       s_axis_tvalid,
    output logic       s_axis_tready,

    // Internal output side to quant_adapter / next stage
    output logic [7:0] out_pixel_u8,
    output logic       out_valid,
    input  logic       out_ready,
    output logic [9:0] out_addr,

    // Image-level status
    output logic img_done
);

  localparam IMG_SIZE = 784;
  localparam LAST_ADDR = IMG_SIZE - 1;
  logic [9:0] addr_reg;

  // FIFO
  logic fifo_write, fifo_read;
  localparam FIFO_DEPTH = 4;
  localparam PTR_W = $clog2(FIFO_DEPTH);
  logic [7:0] fifo_mem[0:FIFO_DEPTH-1];
  logic [PTR_W-1:0] wr_ptr;
  logic [PTR_W-1:0] rd_ptr;
  logic [$clog2(FIFO_DEPTH+1)-1:0] fifo_count;
  logic fifo_full, fifo_empty;
  // FIFO full/empty logic
  assign fifo_full     = (fifo_count == FIFO_DEPTH);
  assign fifo_empty    = (fifo_count == 0);
  assign out_valid     = !fifo_empty;
  assign out_pixel_u8  = fifo_empty ? 8'd0 : fifo_mem[rd_ptr];
  assign s_axis_tready = (!fifo_full) || fifo_read;

  // FIFO write and read logic

  assign fifo_write    = s_axis_tvalid && s_axis_tready;
  assign fifo_read     = out_valid && out_ready;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      wr_ptr <= 0;
      rd_ptr <= 0;
      fifo_count <= 0;
    end else begin
      // only write
      if (fifo_write) begin
        fifo_mem[wr_ptr] <= s_axis_tdata;
        if (wr_ptr == FIFO_DEPTH - 1) begin
          wr_ptr <= 0;
        end else begin
          wr_ptr <= wr_ptr + 1;
        end
      end
      // only read
      if (fifo_read) begin
        if (rd_ptr == FIFO_DEPTH - 1) begin
          rd_ptr <= 0;
        end else begin
          rd_ptr <= rd_ptr + 1;
        end
      end

      if (fifo_write && !fifo_read) begin
        fifo_count <= fifo_count + 1;
      end else if (!fifo_write && fifo_read) begin
        fifo_count <= fifo_count - 1;
      end
    end
  end

  // Address counter and image done logic
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      addr_reg <= 0;
      img_done <= 0;
    end else begin
      img_done <= 0;
      if (fifo_read) begin
        if (addr_reg == LAST_ADDR) begin
          addr_reg <= 0;
          img_done <= 1;
        end else begin
          addr_reg <= addr_reg + 1;
        end
      end
    end
  end
  assign out_addr = addr_reg;





endmodule
