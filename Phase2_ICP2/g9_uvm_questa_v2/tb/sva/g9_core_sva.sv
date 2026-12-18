//------------------------------------------------------------------------------
// g9_core_sva: checks on the ports of cnn_integration_top, plus the debug
// ports and a few internal names reached through the bind.
// Bound to cnn_integration_top in g9_binds.sv.
//
//   Protocol      AX-03/04 on the two core ports
//   Reset         A-CO-11 (tready half), AX-09 (our driver), A-RS-01
//   Framing       A-CO-03 one result per image, S-13 pixel conservation
//   Timing        A-CO-04 fixed latency, A-CO-05 no deadlock, S-11 FC spacing
//
// All checks sample on posedge clk. The aux counters below are updated in
// always_ff blocks; Group 7's RTL uses non-blocking assignments, so these
// blocks see the same pre-edge values the assertions sample.
//------------------------------------------------------------------------------
`include "g9_sva_defs.svh"

module g9_core_sva #(
    // A-CO-04: Group 7's spec gives 391 cycles from the last pixel to
    // fc_out_valid. Counted from the clock edge on which the last pixel is
    // accepted (how our monitors and SVA sample), that is 391 + 1 = 392 edges.
    parameter int LAT_SPEC   = 391,
    parameter int LAT_EDGES  = LAT_SPEC + 1,
    // A-CO-05: upper bound on last pixel -> fc_out_valid, counting only cycles
    // in which the output is not blocked. Measured (Verilator, 13 Dec): 392
    // alone, up to 707 in long back-to-back streams, where the flatten FIFO
    // fills and holds the wait there. 800 leaves a margin over 707.
    parameter int MAX_WAIT   = 800,
    parameter int IMG_PIXELS = 784
) (
    input logic         clk,
    input logic         rst_n,
    // core ports
    input logic [7:0]   s_axis_tdata,
    input logic         s_axis_tvalid,
    input logic         s_axis_tready,
    input logic [127:0] fc_out_data,
    input logic         fc_out_valid,
    input logic         fc_out_ready,
    // internal / debug nets of cnn_integration_top
    input logic         quant_out_valid,
    input logic         quant_out_ready,
    input logic         flat_out_valid,
    input logic         flat_out_ready,
    input logic [8:0]   flat_beat_idx,
    // states and counters deeper down (A-RS-01)
    input logic         conv_state,       // conv_ctrl: S_IDLE = 0
    input logic [1:0]   fc_state,         // fc_layer : IDLE = 0
    input logic [9:0]   in_addr,          // input_interface addr_reg
    input logic [2:0]   in_fifo_count,    // input_interface fifo_count
    input logic [3:0]   mp_fifo_count,    // mp_output_handler count
    input int unsigned  flat_fifo_count   // flatten_fifo count
);

    wire px_hs  = s_axis_tvalid && s_axis_tready;
    wire res_hs = fc_out_valid && fc_out_ready;
    wire q_hs   = quant_out_valid && quant_out_ready;
    wire fc_hs  = flat_out_valid && flat_out_ready;

    //--------------------------------------------------------------------------
    // Aux counters
    //--------------------------------------------------------------------------
    int unsigned px_cnt;        // pixels of the current image accepted (0..783)
    int unsigned imgs_done;     // images fully accepted since reset
    int unsigned results;       // result handshakes since reset
    int          px_in, px_out; // S-13: pixels into the core / out of quant_adapter
    bit          img_alone;     // A-CO-04: this image started with the core empty
                                //          and has had no input gaps so far
    wire         last_px  = px_hs && (px_cnt == IMG_PIXELS - 1);
    wire         first_px = px_hs && (px_cnt == 0);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            px_cnt <= 0; imgs_done <= 0; results <= 0; px_in <= 0; px_out <= 0; img_alone <= 0;
        end else begin
            // first pixel: alone if every earlier image already gave its result
            // (counts the result handshake in this same cycle too)
            if (first_px) img_alone <= (imgs_done == results + (res_hs ? 1 : 0));
            // a TB gap inside the image (valid low) breaks the no-stall condition
            else if (px_cnt > 0 && !s_axis_tvalid) img_alone <= 0;
            if (px_hs) begin
                px_in <= px_in + 1;
                if (px_cnt == IMG_PIXELS - 1) begin
                    px_cnt    <= 0;
                    imgs_done <= imgs_done + 1;
                end else px_cnt <= px_cnt + 1;
            end
            if (q_hs)   px_out  <= px_out + 1;
            if (res_hs) results <= results + 1;
        end
    end

    // A-CO-05: per-image wait, counting only cycles where the output is not
    // blocked by a result waiting for fc_out_ready. Ring of 8 images.
    int unsigned ub_cnt;                    // "unblocked" cycle counter
    int unsigned wait_q [8];
    int unsigned wq_wr, wq_rd;
    int unsigned oldest_wait;               // unblocked cycles the oldest image has waited
    logic        fc_valid_q;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            ub_cnt <= 0; wq_wr <= 0; wq_rd <= 0; fc_valid_q <= 1'b0;
        end else begin
            if (!(fc_out_valid && !fc_out_ready)) ub_cnt <= ub_cnt + 1;
            if (last_px) begin
                wait_q[wq_wr % 8] <= ub_cnt;
                wq_wr <= wq_wr + 1;
            end
            // a new result is offered: the oldest waiting image is served
            if (fc_out_valid && !fc_valid_q && wq_rd != wq_wr) wq_rd <= wq_rd + 1;
            fc_valid_q <= fc_out_valid;
        end
    end
    assign oldest_wait = (wq_rd != wq_wr) ? (ub_cnt - wait_q[wq_rd % 8]) : 0;

    //--------------------------------------------------------------------------
    // Protocol: AX-03/04 on the core ports
    //--------------------------------------------------------------------------
    a_port_ctrl_known : assert property (@(posedge clk) disable iff (!rst_n)
        !$isunknown({s_axis_tready, fc_out_valid}))
        else `G9_FAIL("core: s_axis_tready or fc_out_valid is X/Z");

    a_port_data_known : assert property (@(posedge clk) disable iff (!rst_n)
        fc_out_valid |-> !$isunknown(fc_out_data))
        else `G9_FAIL("core: fc_out_data has X/Z while fc_out_valid is high");

    a_drv_data_known : assert property (@(posedge clk) disable iff (!rst_n)
        s_axis_tvalid |-> !$isunknown(s_axis_tdata))
        else `G9_FAIL("TB driver: s_axis_tdata has X/Z while s_axis_tvalid is high");

    //--------------------------------------------------------------------------
    // Reset
    //--------------------------------------------------------------------------
    // A-CO-11 (tready half; the fc_out_valid half is in result_if)
    a_ready_after_reset : assert property (@(posedge clk)
        $rose(rst_n) |-> s_axis_tready)
        else `G9_FAIL("A-CO-11: s_axis_tready not high on the first cycle after reset");

    // AX-09: our pix driver sees reset one edge late, so valid must be low
    // from the 2nd sampled reset cycle on
    a_drv_no_valid_in_reset : assert property (@(posedge clk)
        !rst_n ##1 !rst_n |-> !s_axis_tvalid)
        else `G9_FAIL("AX-09: TB driver keeps s_axis_tvalid high during reset");

    // A-RS-01: everything back to its reset state
    a_reset_state : assert property (@(posedge clk)
        $rose(rst_n) |-> (conv_state == 1'b0) && (fc_state == 2'd0) && (in_addr == 0) &&
                         (in_fifo_count == 0) && (mp_fifo_count == 0) &&
                         (flat_fifo_count == 0) && (flat_beat_idx == 0))
        else `G9_FAIL($sformatf("A-RS-01: not idle after reset: conv=%0d fc=%0d addr=%0d in_fifo=%0d mp_fifo=%0d flat_fifo=%0d beat=%0d",
                                conv_state, fc_state, in_addr, in_fifo_count, mp_fifo_count, flat_fifo_count, flat_beat_idx));

    //--------------------------------------------------------------------------
    // Framing and counters
    //--------------------------------------------------------------------------
    // A-CO-03: never a result without a fully accepted image behind it
    a_one_result_per_image : assert property (@(posedge clk) disable iff (!rst_n)
        res_hs |-> imgs_done > results)
        else `G9_FAIL($sformatf("A-CO-03: result #%0d but only %0d images accepted", results + 1, imgs_done));

    // S-13: pixels in minus pixels out of quant_adapter stays in 0..5
    a_pixel_conservation : assert property (@(posedge clk) disable iff (!rst_n)
        (px_in - px_out >= 0) && (px_in - px_out <= 5))
        else `G9_FAIL($sformatf("S-13: %0d pixels in, %0d out of quant_adapter (difference must be 0..5)", px_in, px_out));

    //--------------------------------------------------------------------------
    // Timing and latency
    //--------------------------------------------------------------------------
    // A-CO-04: image on its own (core empty when its first pixel came, no
    // input gaps). That is the condition Group 7 measured 391 cycles under.
    a_latency : assert property (@(posedge clk) disable iff (!rst_n)
        last_px && img_alone |-> ##LAT_EDGES (fc_out_valid && !$past(fc_out_valid)))
        else `G9_FAIL($sformatf("A-CO-04: fc_out_valid did not rise %0d cycles after the last pixel (spec %0d)", LAT_EDGES, LAT_SPEC));

    // A-CO-05: no image waits more than MAX_WAIT unblocked cycles for its result
    a_no_deadlock : assert property (@(posedge clk) disable iff (!rst_n)
        oldest_wait <= MAX_WAIT)
        else `G9_FAIL($sformatf("A-CO-05: an image has waited %0d cycles for its result (max %0d)", oldest_wait, MAX_WAIT));

    // S-11: FC takes a word at most once every 5 cycles
    a_fc_input_spacing : assert property (@(posedge clk) disable iff (!rst_n)
        fc_hs |=> !fc_hs [*4])
        else `G9_FAIL("S-11: FC took two words less than 5 cycles apart");

    //--------------------------------------------------------------------------
    // Covers
    //--------------------------------------------------------------------------
    c_latency_alone    : cover property (@(posedge clk) disable iff (!rst_n) last_px && img_alone);
    c_overlap          : cover property (@(posedge clk) disable iff (!rst_n) first_px && (imgs_done > results));  // F-CO-15: next image starts while the previous one computes
    c_result_handshake : cover property (@(posedge clk) disable iff (!rst_n) res_hs);
    c_in_fifo_full     : cover property (@(posedge clk) disable iff (!rst_n) (px_in - px_out) == 5);
    c_fc_word          : cover property (@(posedge clk) disable iff (!rst_n) fc_hs);
    // A-RS-02: reset hits each FSM in each of its states.
    // The RTL resets synchronously: the first edge that samples rst_n low
    // moves the FSM from its current state to IDLE. So the state that counts
    // is the one sampled on that same edge ($fell(rst_n)), not the one a
    // cycle earlier. (The first version looked one cycle early and reported
    // c_rst_fc_wait as hit while code coverage showed WAIT_INPUT -> IDLE
    // never happened, 18 Dec.)
    c_rst_conv_round1  : cover property (@(posedge clk) $fell(rst_n) && conv_state == 1'b1);
    c_rst_fc_wait      : cover property (@(posedge clk) $fell(rst_n) && fc_state == 2'd1);
    c_rst_fc_compute   : cover property (@(posedge clk) $fell(rst_n) && fc_state == 2'd2);
    c_rst_fc_done      : cover property (@(posedge clk) $fell(rst_n) && fc_state == 2'd3);
    c_rst_mid_image    : cover property (@(posedge clk) $fell(rst_n) && px_cnt > 0);

endmodule : g9_core_sva
