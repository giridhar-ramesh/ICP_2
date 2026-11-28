
`timescale 1ns/1ps

module tb_group7_dut_multicore;
  localparam int NUM_ACCEL = 2;
  localparam int IMAGES = 3;
  localparam int PIXELS = 784;
  localparam int INPUT_BEATS = IMAGES * PIXELS / 4;
  localparam int OUTPUT_BEATS = IMAGES * 4;

  logic clk = 0, rst_n = 0;

  logic [3:0] awaddr = 0;
  logic awvalid = 0, awready;
  logic [31:0] wdata = 0;
  logic wvalid = 0, wready;
  logic [1:0] bresp;
  logic bvalid;

  logic [31:0] in_data = 0, out_data;
  logic in_valid = 0, in_ready, in_last = 0;
  logic out_valid, out_ready, out_last;
  logic [3:0] out_keep;

  logic [7:0] pixels0 [0:PIXELS-1];
  logic [7:0] pixels6 [0:PIXELS-1];
  logic [7:0] pixels1 [0:PIXELS-1];
  logic [127:0] result0 [0:0], result6 [0:0], result1 [0:0];

  int input_count = 0;
  int routed_pixels = 0;
  int core0_pixels = 0, core1_pixels = 0;
  int output_count = 0;
  int cycle = 0;
  int stalled_cycles = 0;
  int last_stall_remaining = 3;
  bit previous_stall = 0;
  bit core0_result_seen = 0, overlapped = 0;
  logic [36:0] stalled_output;

  always #5 clk = ~clk;

  // Insert repeatable S2MM backpressure and stall the package-final beat.
  assign out_ready = rst_n && (cycle % 5 != 0) &&
                     !(out_last && last_stall_remaining > 0);

  router_top_g5 #(.NUM_ACCEL(NUM_ACCEL)) dut (
      .aclk(clk), .aresetn(rst_n),
      .s_axi_lite_awaddr(awaddr), .s_axi_lite_awvalid(awvalid),
      .s_axi_lite_awready(awready), .s_axi_lite_wdata(wdata),
      .s_axi_lite_wstrb(4'hf), .s_axi_lite_wvalid(wvalid),
      .s_axi_lite_wready(wready), .s_axi_lite_bresp(bresp),
      .s_axi_lite_bvalid(bvalid), .s_axi_lite_bready(1'b1),
      .s_axi_lite_araddr(4'd0), .s_axi_lite_arvalid(1'b0),
      .s_axi_lite_arready(), .s_axi_lite_rdata(), .s_axi_lite_rresp(),
      .s_axi_lite_rvalid(), .s_axi_lite_rready(1'b1),
      .s_axis_tdata(in_data), .s_axis_tkeep(4'hf), .s_axis_tvalid(in_valid),
      .s_axis_tready(in_ready), .s_axis_tlast(in_last),
      .m_axis_tdata(out_data), .m_axis_tkeep(out_keep), .m_axis_tvalid(out_valid),
      .m_axis_tready(out_ready), .m_axis_tlast(out_last)
  );

  function automatic logic [7:0] pixel_at(input int absolute_index);
    int pixel_index;
    pixel_index = absolute_index % PIXELS;
    case (absolute_index / PIXELS)
      0: return pixels0[pixel_index];
      1: return pixels6[pixel_index];
      2: return pixels1[pixel_index];
      default: return 'x;
    endcase
  endfunction

  function automatic logic [127:0] expected_result(input int image);
    case (image)
      0: return result0[0];
      1: return result6[0];
      2: return result1[0];
      default: return 'x;
    endcase
  endfunction

  task automatic set_package_size;
    @(negedge clk);
    awaddr = 4'h0;
    wdata = IMAGES;
    awvalid = 1;
    wvalid = 1;
    fork
      begin
        do @(posedge clk); while (!awready);
        @(negedge clk);
        awvalid = 0;
      end
      begin
        do @(posedge clk); while (!wready);
        @(negedge clk);
        wvalid = 0;
      end
    join
    do @(posedge clk); while (!bvalid);
    if (bresp !== 2'b00)
      $fatal(1, "PKG_SIZE write failed: BRESP=%b", bresp);
    @(negedge clk);
  endtask

  initial begin
    $readmemh("tb/integration/data/mnist_sample0_input_u8.hex", pixels0);
    $readmemh("tb/integration/data/mnist_sample6_input_u8.hex", pixels6);
    $readmemh("tb/integration/data/mnist_sample1_input_u8.hex", pixels1);
    $readmemh("tb/integration/data/mnist_sample0_expected_fc_rtl_packed128.hex", result0);
    $readmemh("tb/integration/data/mnist_sample6_expected_fc_rtl_packed128.hex", result6);
    $readmemh("tb/integration/data/mnist_sample1_expected_fc_rtl_packed128.hex", result1);
    for (int i = 0; i < IMAGES*PIXELS; i++)
      if ($isunknown(pixel_at(i))) $fatal(1, "Missing input vector at pixel %0d", i);
    if ($isunknown(result0[0]) || $isunknown(result6[0]) || $isunknown(result1[0]) ||
        result0[0] == result6[0] || result0[0] == result1[0] || result6[0] == result1[0])
      $fatal(1, "Load three distinct reference results from the package root");

    repeat (4) @(negedge clk);
    rst_n = 1;
    set_package_size();

    for (int beat = 0; beat < INPUT_BEATS; beat++) begin
      for (int lane = 0; lane < 4; lane++)
        in_data[8*lane +: 8] = pixel_at(4*beat + lane);
      in_valid = 1;
      in_last = (beat == INPUT_BEATS-1);
      do @(posedge clk); while (!in_ready);
      @(negedge clk);
    end
    in_valid = 0;
    in_last = 0;

    wait (output_count == OUTPUT_BEATS);
    repeat (32) @(negedge clk);
    if (input_count != INPUT_BEATS || routed_pixels != IMAGES*PIXELS ||
        core0_pixels != 2*PIXELS || core1_pixels != PIXELS || output_count != OUTPUT_BEATS)
      $fatal(1, "Unexpected totals: input=%0d routed=%0d core0=%0d core1=%0d output=%0d",
             input_count, routed_pixels, core0_pixels, core1_pixels, output_count);
    if (!overlapped || stalled_cycles == 0 || last_stall_remaining != 0)
      $fatal(1, "Test did not exercise overlapping inference and output backpressure");
    $display("PASS: 588 input beats, 2352 routed pixels, 12 ordered output beats, %0d stalled output cycles.",
             stalled_cycles);
    $finish;
  end

  always @(posedge clk) begin : monitor
    int image, expected_core;
    logic [127:0] expected;
    if (rst_n) begin
      cycle <= cycle + 1;
      if (in_valid && in_ready) begin
        if (in_last !== (input_count == INPUT_BEATS-1))
          $fatal(1, "Incorrect input TLAST at beat %0d", input_count);
        input_count++;
      end

      if ((dut.ri_out_valid[0] && dut.ri_out_ready[0]) &&
          (dut.ri_out_valid[1] && dut.ri_out_ready[1]))
        $fatal(1, "One input pixel was transferred to both cores");

      for (int core = 0; core < NUM_ACCEL; core++) begin
        if (dut.ri_out_valid[core] && dut.ri_out_ready[core]) begin
          image = routed_pixels / PIXELS;
          expected_core = image % NUM_ACCEL;
          if (routed_pixels >= IMAGES*PIXELS || core != expected_core ||
              dut.ri_out_data[core] !== pixel_at(routed_pixels))
            $fatal(1, "Routing mismatch at pixel %0d, actual core %0d expected core %0d",
                   routed_pixels, core, expected_core);
          if (routed_pixels % PIXELS == 0)
            $display("Image %0d started on core %0d", image, core);
          if (routed_pixels == PIXELS && !core0_result_seen && !dut.fc_out_valid[0])
            overlapped = 1;
          if (core == 0) core0_pixels++;
          else core1_pixels++;
          routed_pixels++;
        end
      end
      if (dut.fc_out_valid[0]) core0_result_seen = 1;

      if (previous_stall &&
          (out_valid !== 1'b1 || {out_data, out_keep, out_last} !== stalled_output))
        $fatal(1, "Output changed during backpressure");
      previous_stall = out_valid && !out_ready;
      if (previous_stall) begin
        stalled_output = {out_data, out_keep, out_last};
        stalled_cycles++;
        if (out_last && last_stall_remaining > 0) last_stall_remaining <= last_stall_remaining-1;
      end

      if (out_valid && out_ready) begin
        if (output_count >= OUTPUT_BEATS) $fatal(1, "Unexpected extra result beat");
        image = output_count / 4;
        expected = expected_result(image);
        if (out_data !== expected[32*(output_count % 4) +: 32] ||
            out_keep !== 4'hf || out_last !== (output_count == OUTPUT_BEATS-1))
          $fatal(1, "Result beat %0d mismatch: data=%08h keep=%h last=%b",
                 output_count, out_data, out_keep, out_last);
        if (output_count % 4 == 3)
          $display("Image %0d result matched; TLAST=%b", image, out_last);
        output_count++;
      end
    end
  end

  initial #200000 $fatal(1, "Multi-core DUT test timed out");
endmodule

