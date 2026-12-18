`timescale 1ns/1ps
//------------------------------------------------------------------------------
// tb_latency: measures the latency of cnn_integration_top without UVM.
// Runs with any simulator (Vivado xsim, Questa, Verilator).
//
// For each case it prints, per image:
//   EDGES  = clock edges from the edge that accepts pixel 783 to the first
//            edge that samples fc_out_valid high (how our monitors and SVA count)
//   CYCLES = EDGES - 1 (whole clock cycles strictly between the two edges)
// Cases: one image alone, and two images back to back, at FIFO depth DEPTH.
// Needs weights_0.txt .. weights_9.txt and the sample hex file in the run folder.
//------------------------------------------------------------------------------
module tb_latency #(parameter int DEPTH = 128);
  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;
  logic [7:0] d = 0; logic v = 0, r; logic [127:0] od; logic ov; logic ordy = 1;

  cnn_integration_top #(.FLATTEN_FIFO_DEPTH(DEPTH)) dut (
      .clk, .rst_n, .s_axis_tdata(d), .s_axis_tvalid(v), .s_axis_tready(r),
      .fc_out_data(od), .fc_out_valid(ov), .fc_out_ready(ordy),
      .quant_out_valid(), .line_tap_valid(), .win_out_valid(), .conv_out_valid(), .conv_out_ready(),
      .conv_out_row(), .conv_out_col(), .conv_out_round(), .flat_out_ready(), .flat_out_valid(),
      .flat_beat_idx(), .flat_img_done());

  logic [7:0] img [784];
  int unsigned edge_no = 0;                 // edge counter
  int unsigned last_px_edge [$];            // edge on which pixel 783 was accepted
  int unsigned px = 0;
  bit ov_prev = 0;

  always @(posedge clk) begin
    edge_no++;
    if (rst_n && v && r) begin
      if (px == 783) begin last_px_edge.push_back(edge_no); px = 0; end
      else px++;
    end
    if (rst_n && ov && !ov_prev) begin
      int unsigned e = last_px_edge.pop_front();
      $display("RESULT depth=%0d  EDGES=%0d  CYCLES=%0d  scores=%h", DEPTH, edge_no - e, edge_no - e - 1, od[79:0]);
    end
    ov_prev = rst_n && ov;
  end

  // drive like the UVM driver: 1 ns after the edge, hold valid until ready
  task automatic send();
    for (int i = 0; i < 784; i++) begin
      v <= #1 1; d <= #1 img[i];
      do @(posedge clk); while (r !== 1);
    end
    v <= #1 0;
  endtask

  initial begin
    $readmemh("mnist_sample6_input_u8.hex", img);
    repeat (5) @(posedge clk); #1 rst_n = 1; @(posedge clk);
    $display("=== depth %0d: one image alone", DEPTH);
    send(); repeat (3000) @(posedge clk);
    $display("=== depth %0d: two images back to back", DEPTH);
    send(); send(); repeat (3000) @(posedge clk);
    $finish;
  end
endmodule