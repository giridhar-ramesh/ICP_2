// GRADE 4 COPY of tb/sva/g9_binds.sv (21 Dec), module g9_binds_g4. Same core binds;
// only A-CO-05's limit changes, plus the router checker g4/sva/g9_router_sva.sv
// (23 Dec). The core checker modules are the grade 3 files in tb/sva, unchanged.
// g4/run_g4.do loads g9_binds_g4 as the second top.
//------------------------------------------------------------------------------
// g9_binds: attaches every Group 9 checker to Group 7's RTL.
//
// Nothing in Group 7's files or in tb_top changes. This module only holds
// bind statements; run_v3.do loads it as a second top:
//     vsim ... work.tb_top work.g9_binds
// A bind targets a module name, so it applies to every instance of it
// (one core in grade 3, NUM_ACCEL cores in grade 4).
//------------------------------------------------------------------------------
module g9_binds_g4;

    //--------------------------------------------------------------------------
    // Core ports, debug ports and reset state (cnn_integration_top)
    //--------------------------------------------------------------------------
    // A-CO-05 limit depends on the flatten FIFO depth (grade 3 open item 1).
    // Longest wait measured: 707 cycles at depth 128, 2632 at depth 512 (19 Dec,
    // three seeds, all results exact). 800 covers 128, 3000 covers 512. Depths
    // between 128 and 512 get 3000 too; above 512 has not been measured.
    bind cnn_integration_top g9_core_sva #(.MAX_WAIT((FLATTEN_FIFO_DEPTH > 128) ? 3000 : 800)) u_g9_core_sva (
        .clk            (clk),
        .rst_n          (rst_n),
        .s_axis_tdata   (s_axis_tdata),
        .s_axis_tvalid  (s_axis_tvalid),
        .s_axis_tready  (s_axis_tready),
        .fc_out_data    (fc_out_data),
        .fc_out_valid   (fc_out_valid),
        .fc_out_ready   (fc_out_ready),
        .quant_out_valid(quant_out_valid),
        .quant_out_ready(quant_out_ready),
        .flat_out_valid (flat_out_valid),
        .flat_out_ready (flat_out_ready),
        .flat_beat_idx  (flat_beat_idx),
        .conv_state     (u_conv_top.u_conv_ctrl.state),
        .fc_state       (u_fc_layer.state),
        .in_addr        (u_input_interface.addr_reg),
        .in_fifo_count  (u_input_interface.fifo_count),
        .mp_fifo_count  (u_maxpool.u_out.count),
        .flat_fifo_count(u_flatten.u_fifo.count)
    );

    //--------------------------------------------------------------------------
    // Shared ready/valid checker on the 7 internal links (AX-01..06)
    //--------------------------------------------------------------------------
    bind cnn_integration_top g9_vr_checker #(.DW(18), .SYNC_RST(1), .NAME("L2 input_interface->quant_adapter"))
        u_g9_vr_l2 (.clk(clk), .rst_n(rst_n), .valid(input_out_valid), .ready(input_out_ready),
                    .payload({input_pixel_u8, input_addr}));

    bind cnn_integration_top g9_vr_checker #(.DW(19), .SYNC_RST(1), .NAME("L3 quant_adapter->line_buffer"))
        u_g9_vr_l3 (.clk(clk), .rst_n(rst_n), .valid(quant_out_valid), .ready(quant_out_ready),
                    .payload({quant_pixel_s8, quant_addr, quant_img_done}));

    bind cnn_integration_top g9_vr_checker #(.DW(34), .SYNC_RST(1), .NAME("L4 line_buffer->window_generator"))
        u_g9_vr_l4 (.clk(clk), .rst_n(rst_n), .valid(line_tap_valid), .ready(tap_ready),
                    .payload({tap_top, tap_mid, tap_bot, tap_row, tap_col}));

    bind cnn_integration_top g9_vr_checker #(.DW(82), .SYNC_RST(1), .COVER_B2B(0), .NAME("L5 window_generator->conv_top"))
        u_g9_vr_l5 (.clk(clk), .rst_n(rst_n), .valid(win_out_valid), .ready(win_out_ready),
                    .payload({w00, w01, w02, w10, w11, w12, w20, w21, w22, win_row, win_col}));

    bind cnn_integration_top g9_vr_checker #(.DW(139), .SYNC_RST(0), .NAME("L6 conv_top->maxpool2x2"))
        u_g9_vr_l6 (.clk(clk), .rst_n(rst_n), .valid(conv_out_valid), .ready(conv_out_ready),
                    .payload({conv_packed_data, conv_out_row, conv_out_col, conv_out_round}));

    bind cnn_integration_top g9_vr_checker #(.DW(128), .SYNC_RST(1), .COVER_B2B(0), .NAME("L7 maxpool2x2->flatten"))
        u_g9_vr_l7 (.clk(clk), .rst_n(rst_n), .valid(mp_out_valid), .ready(mp_out_ready),
                    .payload(mp_out_data));

    bind cnn_integration_top g9_vr_checker #(.DW(137), .SYNC_RST(1), .COVER_B2B(0), .NAME("L8 flatten->fc_layer"))
        u_g9_vr_l8 (.clk(clk), .rst_n(rst_n), .valid(flat_out_valid), .ready(flat_out_ready),
                    .payload({flat_out_data, flat_beat_idx}));

    //--------------------------------------------------------------------------
    // Line-up checks between blocks (cnn_integration_top)
    //--------------------------------------------------------------------------
    bind cnn_integration_top g9_lb_sva u_g9_lb_sva (
        .clk(clk), .rst_n(rst_n),
        .quant_out_valid(quant_out_valid), .quant_out_ready(quant_out_ready), .quant_addr(quant_addr),
        .tap_row(tap_row), .tap_col(tap_col));

    bind cnn_integration_top g9_mp_link_sva u_g9_mp_link_sva (
        .clk(clk), .rst_n(rst_n),
        .conv_out_valid(conv_out_valid), .conv_out_ready(conv_out_ready),
        .conv_out_row(conv_out_row), .conv_out_col(conv_out_col), .conv_out_round(conv_out_round),
        .mp_row(u_maxpool.u_in.row_r), .mp_col(u_maxpool.u_in.col_r), .mp_grp(u_maxpool.u_in.grp_r));

    bind cnn_integration_top g9_fc_link_sva u_g9_fc_link_sva (
        .clk(clk), .rst_n(rst_n),
        .flat_out_valid(flat_out_valid), .flat_out_ready(flat_out_ready),
        .flat_beat_idx(flat_beat_idx), .chunk_count(u_fc_layer.chunk_count));

    //--------------------------------------------------------------------------
    // Block checkers
    //--------------------------------------------------------------------------
    bind conv_ctrl g9_conv_ctrl_sva u_g9_conv_ctrl_sva (
        .clk(clk), .rst_n(rst_n), .state(state), .in_valid(in_valid), .in_ready(in_ready),
        .out_valid(out_valid), .out_ready(out_ready));

    bind conv_top g9_conv_top_sva u_g9_conv_top_sva (
        .rst_n(rst_n), .ctrl_out_valid(ctrl_out_valid), .engine_out_valid(engine_out_valid));

    bind maxpool2x2 g9_mp_sva #(.FIFO_DEPTH(8)) u_g9_mp_sva (
        .clk(clk), .rst_n(rst_n), .count(u_out.count), .a_valid(u_win.a_valid),
        .b_valid(win_valid), .emit(emit));

    bind flatten_fifo g9_flat_sva #(.FIFO_DEPTH(FIFO_DEPTH), .CW(FIFO_CW)) u_g9_flat_sva (
        .clk(clk), .rst_n(rst_n), .push(push), .pop(pop), .full(full), .empty(empty), .count(count));

    bind quant_adapter g9_in_sva u_g9_in_sva (
        .clk(clk), .rst_n(rst_n), .out_valid(out_valid), .out_ready(out_ready),
        .out_img_done(out_img_done), .out_addr(out_addr));

    bind fc_layer g9_fc_sva #(.INPUT_SIZE(INPUT_SIZE), .OUTPUT_SIZE(OUTPUT_SIZE)) u_g9_fc_sva (
        .clk(clk), .rst(rst), .state(state), .in_valid(in_valid), .in_ready(in_ready), .in_data(in_data),
        .out_valid(out_valid), .out_ready(out_ready), .chunk_count(chunk_count), .drain_count(drain_count),
        .acc(acc), .bias(bias),
        .weights_0(weights_0), .weights_1(weights_1), .weights_2(weights_2), .weights_3(weights_3),
        .weights_4(weights_4), .weights_5(weights_5), .weights_6(weights_6), .weights_7(weights_7),
        .weights_8(weights_8), .weights_9(weights_9));
    //--------------------------------------------------------------------------
    // Router checker (grade 4): R-01 .. R-15 and covers, see g9_router_sva.sv
    //--------------------------------------------------------------------------
    bind router_input_multi g9_router_sva #(
        .NUM_ACCEL(NUM_ACCEL), .PKG_SIZE_W(PKG_SIZE_W), .BEATS_PER_IMAGE(BEATS_PER_IMAGE),
        .BEAT_CNT_W(BEAT_CNT_W), .ACCEL_IDX_W(ACCEL_IDX_W)) u_g9_router_sva (
        .clk(clk), .rst_n(rst_n),
        .pkg_size_in(pkg_size_in), .s_axis_tdata(s_axis_tdata), .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready), .out_data(out_data), .out_valid(out_valid), .out_ready(out_ready),
        .busy(busy), .state(state), .beat_cnt(beat_cnt), .byte_idx(byte_idx), .target_accel(target_accel),
        .image_cnt(image_cnt), .pkg_size_latched(pkg_size_latched), .data_reg_valid(data_reg_valid));

endmodule : g9_binds_g4
