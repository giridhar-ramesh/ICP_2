
`timescale 1ns/1ps

module tb_group8_dut_smoke;
  logic clk = 0;
  logic rst_n = 0;
  logic [31:0] in_data = 0, out_data;
  logic in_valid = 0, in_ready, in_last = 0;
  logic out_valid, out_last;
  logic [3:0] out_keep;
  logic [7:0] pixels [0:783];
  logic [127:0] expected [0:0];
  int output_beats = 0;

  always #5 clk = ~clk;

  router_top_g5 dut (
      .aclk(clk), .aresetn(rst_n),
      .s_axi_lite_awaddr(4'd0), .s_axi_lite_awvalid(1'b0), .s_axi_lite_awready(),
      .s_axi_lite_wdata(32'd0), .s_axi_lite_wstrb(4'd0), .s_axi_lite_wvalid(1'b0),
      .s_axi_lite_wready(), .s_axi_lite_bresp(), .s_axi_lite_bvalid(),
      .s_axi_lite_bready(1'b1),
      .s_axi_lite_araddr(4'd0), .s_axi_lite_arvalid(1'b0), .s_axi_lite_arready(),
      .s_axi_lite_rdata(), .s_axi_lite_rresp(), .s_axi_lite_rvalid(),
      .s_axi_lite_rready(1'b1),
      .s_axis_tdata(in_data), .s_axis_tkeep(4'hf), .s_axis_tvalid(in_valid),
      .s_axis_tready(in_ready), .s_axis_tlast(in_last),
      .m_axis_tdata(out_data), .m_axis_tkeep(out_keep), .m_axis_tvalid(out_valid),
      .m_axis_tready(1'b1), .m_axis_tlast(out_last)
  );

  initial begin
    $readmemh("tb/integration/data/mnist_sample6_input_u8.hex", pixels);
    $readmemh("tb/integration/data/mnist_sample6_expected_fc_rtl_packed128.hex", expected);
    if ($isunknown(pixels[0]) || $isunknown(expected[0]))
      $fatal(1, "Missing smoke-test vectors. Run from the package root.");

    repeat (4) @(negedge clk);
    rst_n = 1;
    for (int beat = 0; beat < 196; beat++) begin
      for (int lane = 0; lane < 4; lane++)
        in_data[8*lane +: 8] = pixels[4*beat + lane];
      in_valid = 1;
      in_last = (beat == 195);
      do @(posedge clk); while (!in_ready);
      @(negedge clk);
    end
    in_valid = 0;
    in_last = 0;
    wait (output_beats == 4);
    repeat (10) @(negedge clk);
    $display("PASS: Group 8 DUT smoke test (sample 6, four ordered output beats).");
    $finish;
  end

  always @(posedge clk) begin
    if (rst_n && out_valid) begin
      if (output_beats >= 4)
        $fatal(1, "Unexpected extra output beat");
      if (out_data !== expected[0][32*output_beats +: 32] ||
          out_keep !== 4'hf || out_last !== (output_beats == 3))
        $fatal(1, "Unexpected output beat %0d: data=%08h keep=%h last=%b",
               output_beats, out_data, out_keep, out_last);
      output_beats++;
    end
  end

  initial #100000 $fatal(1, "DUT smoke test timed out");
endmodule

