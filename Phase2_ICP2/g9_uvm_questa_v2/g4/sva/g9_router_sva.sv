//------------------------------------------------------------------------------
// g9_router_sva: assertions and covers for router_input_multi (grade 4)
//
// Bound into every router_input_multi by g9_binds_g4. Uses only DUT signals
// (ports and a few internal registers), no bench variables, so the same file
// can go into a formal tool for grade 5. The small "shadow" model below is
// checker logic built from the DUT's own ports; it is not a bench model.
//
// IDs follow the grade 4 plan (section 6). R-11 .. R-15 were added on 23 Dec
// after cross-checking Giri's design-spec router properties (spec R-01, R-02,
// R-09) and the router mutants.
//
//   R-01  at most one core valid, and only the one target_accel points at     concurrent
//   R-02  a core-side valid is held, and its byte stable, until that core is
//         ready (per link)                                                    concurrent
//   R-03  s_axis_tready only in S_STREAMING                                   concurrent
//   R-04  beat_cnt 0..195, image_cnt below the latched pkg_size               deferred immediate
//   R-05  target_accel only changes at an image end, a package start or reset concurrent
//   R-06  the latched pkg_size does not change during a package               concurrent
//   R-07  busy equals "state is not idle"                                     deferred immediate
//   R-08  after the last byte of the last image: S_IDLE on the next cycle     concurrent
//   R-09  progress: when the target core takes the 4th byte of a beat,
//         s_axis_tready is high in that same cycle; beats are never closer
//         than 4 cycles                                                       concurrent
//   R-10  first cycle after reset: S_IDLE, counters 0, no core valid,
//         s_axis_tready and busy low                                          concurrent
//   R-11  a package delivers exactly 784 x pkg_size bytes (= 196 x pkg_size
//         beats) before the router goes idle (spec R-01)                      concurrent
//   R-12  no byte reaches a core unless an accepted byte is waiting for it
//         (with R-15: every accepted byte leaves exactly once) (spec R-02)     concurrent
//   R-13  image n of a package goes to core n mod NUM_ACCEL, from core 0 for
//         every package, counted from the bytes actually delivered (spec R-09,
//         F-IR-13/14)                                                         concurrent
//   R-14  each byte a core takes is the next byte of the last accepted DMA
//         beat, [7:0] first (F-IR-02/03)                                      concurrent
//   R-15  no new DMA beat is accepted while bytes of the previous one are
//         still waiting (except in the cycle its last byte leaves)            concurrent
//
//   Covers RC-01..: packages of 1, 2..9, 10..1023 and 1024 images finishing,
//   round robin wrapping from the last core to core 0, the target core
//   blocking for 64+ cycles while another core is free, the next package's first beat taken
//   in the last-byte cycle, pkg_size 0 offered, a reset in each router state,
//   image_cnt reaching 1023.
//------------------------------------------------------------------------------
`include "g9_sva_defs.svh"

module g9_router_sva #(
    parameter int NUM_ACCEL       = 2,
    parameter int PKG_SIZE_W      = 11,
    parameter int BEATS_PER_IMAGE = 196,
    parameter int BEAT_CNT_W      = 8,
    parameter int ACCEL_IDX_W     = 1
) (
    input logic                   clk,
    input logic                   rst_n,
    // ports
    input logic [PKG_SIZE_W-1:0]  pkg_size_in,
    input logic [31:0]            s_axis_tdata,
    input logic                   s_axis_tvalid,
    input logic                   s_axis_tready,
    input logic [7:0]             out_data  [NUM_ACCEL],
    input logic                   out_valid [NUM_ACCEL],
    input logic                   out_ready [NUM_ACCEL],
    input logic                   busy,
    // internal registers
    input logic                   state,            // 0 = S_IDLE, 1 = S_STREAMING
    input logic [BEAT_CNT_W-1:0]  beat_cnt,
    input logic [1:0]             byte_idx,
    input logic [ACCEL_IDX_W-1:0] target_accel,
    input logic [PKG_SIZE_W-1:0]  image_cnt,
    input logic [PKG_SIZE_W-1:0]  pkg_size_latched,
    input logic                   data_reg_valid
);

    localparam int IMG_BYTES = BEATS_PER_IMAGE * 4;

    //--------------------------------------------------------------------------
    // Helper signals
    //--------------------------------------------------------------------------
    logic [NUM_ACCEL-1:0] v_vec, fire_vec;
    logic                 out_fire;       // some core took a byte this cycle
    int                   fire_core;      // which one (valid only with out_fire)
    logic [7:0]           fire_byte;
    logic                 dma_fire;
    logic                 pkg_start;      // RTL condition IDLE -> STREAMING
    logic                 last_byte_img;  // internal view: 4th byte of beat 195
    logic                 pkg_end;        // last byte of the last image leaves

    always_comb begin
        fire_core = 0;
        fire_byte = '0;
        for (int k = 0; k < NUM_ACCEL; k++) begin
            v_vec[k]    = out_valid[k];
            fire_vec[k] = out_valid[k] && out_ready[k];
            if (fire_vec[k]) begin
                fire_core = k;
                fire_byte = out_data[k];
            end
        end
    end
    assign out_fire      = |fire_vec;
    assign dma_fire      = s_axis_tvalid && s_axis_tready;
    assign pkg_start     = !state && s_axis_tvalid && (pkg_size_in != '0);
    assign last_byte_img = (byte_idx == 2'd3) && (beat_cnt == BEAT_CNT_W'(BEATS_PER_IMAGE - 1));
    assign pkg_end       = out_fire && last_byte_img && (image_cnt == pkg_size_latched - 1'b1);

    //--------------------------------------------------------------------------
    // Shadow model from the DUT ports (for R-11 .. R-15)
    //--------------------------------------------------------------------------
    logic [31:0]           sh_data;    // last accepted beat
    logic [2:0]            sh_left;    // its bytes not yet delivered (0..4)
    logic [1:0]            sh_idx;     // next byte of it
    int unsigned           px_in_img;  // bytes delivered of the current image
    int unsigned           img_in_pkg; // images completed in this busy period
    logic [PKG_SIZE_W-1:0] bb_pkg;     // pkg_size seen at the package start
    int unsigned           since_beat; // cycles since the last accepted beat

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            sh_left    <= '0;
            sh_idx     <= '0;
            px_in_img  <= 0;
            img_in_pkg <= 0;
            since_beat <= 4;
        end else begin
            // bytes of the beat in hand
            if (dma_fire) begin
                sh_data <= s_axis_tdata;
                sh_left <= 3'd4;
                sh_idx  <= '0;
            end else if (out_fire) begin
                sh_left <= sh_left - 1'b1;
                sh_idx  <= sh_idx + 1'b1;
            end
            // package position, from delivered bytes only
            if (!busy) begin
                px_in_img  <= 0;
                img_in_pkg <= 0;
            end else if (out_fire) begin
                if (px_in_img == IMG_BYTES - 1) begin
                    px_in_img  <= 0;
                    img_in_pkg <= img_in_pkg + 1;
                end else
                    px_in_img <= px_in_img + 1;
            end
            if (pkg_start) bb_pkg <= pkg_size_in;
            since_beat <= dma_fire ? 1 : ((since_beat < 4) ? since_beat + 1 : 4);
        end
    end

    // core that the next byte must go to
    int unsigned exp_core;
    assign exp_core = img_in_pkg % NUM_ACCEL;

    //--------------------------------------------------------------------------
    // Assertions
    //--------------------------------------------------------------------------
    // R-01
    a_r01_one_valid : assert property (@(posedge clk) disable iff (!rst_n)
        $onehot0(v_vec) && (v_vec == '0 || v_vec[target_accel]))
        else `G9_FAIL($sformatf("R-01 router: core valids %b, target_accel %0d", v_vec, target_accel));

    // R-02, one per link
    for (genvar k = 0; k < NUM_ACCEL; k++) begin : g_link
        a_r02_hold : assert property (@(posedge clk) disable iff (!rst_n)
            out_valid[k] && !out_ready[k] |=> out_valid[k] && $stable(out_data[k]))
            else `G9_FAIL($sformatf("R-02 router: link to core %0d dropped valid or changed its byte before the handshake", k));
    end

    // R-03
    a_r03_tready_streaming : assert property (@(posedge clk) disable iff (!rst_n)
        s_axis_tready |-> state)
        else `G9_FAIL("R-03 router: s_axis_tready high outside S_STREAMING");

    // R-04 and R-07 (deferred immediate)
    always_comb begin
        if (rst_n === 1'b1) begin
            a_r04_beat_cnt : assert final (beat_cnt <= BEAT_CNT_W'(BEATS_PER_IMAGE - 1))
                else `G9_FAIL($sformatf("R-04 router: beat_cnt %0d out of range", beat_cnt));
            if (state) begin
                a_r04_image_cnt : assert final (image_cnt < pkg_size_latched)
                    else `G9_FAIL($sformatf("R-04 router: image_cnt %0d not below pkg_size %0d", image_cnt, pkg_size_latched));
            end
            a_r07_busy : assert final (busy == state)
                else `G9_FAIL($sformatf("R-07 router: busy %b but state %b", busy, state));
        end
    end

    // R-05
    a_r05_target_change : assert property (@(posedge clk) disable iff (!rst_n)
        !$stable(target_accel) |-> $past(pkg_start || (out_fire && last_byte_img) || !rst_n))
        else `G9_FAIL($sformatf("R-05 router: target_accel changed to %0d outside an image end or package start", target_accel));

    // R-06
    a_r06_pkg_stable : assert property (@(posedge clk) disable iff (!rst_n)
        state && $past(state) && $past(rst_n) |-> $stable(pkg_size_latched))
        else `G9_FAIL("R-06 router: latched pkg_size changed during a package");

    // R-08
    a_r08_idle_after_end : assert property (@(posedge clk) disable iff (!rst_n)
        pkg_end |=> !state)
        else `G9_FAIL("R-08 router: not idle after the last byte of the last image");

    // R-09
    a_r09_ready_on_4th_byte : assert property (@(posedge clk) disable iff (!rst_n)
        out_fire && byte_idx == 2'd3 |-> s_axis_tready)
        else `G9_FAIL("R-09 router: 4th byte of a beat taken but s_axis_tready low in that cycle");
    a_r09_beat_spacing : assert property (@(posedge clk) disable iff (!rst_n)
        dma_fire |-> since_beat >= 4)
        else `G9_FAIL($sformatf("R-09 router: two DMA beats only %0d cycles apart", since_beat));

    // R-10
    a_r10_after_reset : assert property (@(posedge clk)
        $rose(rst_n) |-> !state && !busy && !s_axis_tready && !data_reg_valid && v_vec == '0 &&
                         beat_cnt == '0 && byte_idx == '0 && target_accel == '0 && image_cnt == '0)
        else `G9_FAIL("R-10 router: not in its reset state on the first cycle after reset");

    // R-11
    a_r11_pkg_bytes : assert property (@(posedge clk) disable iff (!rst_n)
        $fell(busy) && $past(rst_n) |-> img_in_pkg == bb_pkg && px_in_img == 0)
        else `G9_FAIL($sformatf("R-11 router: went idle after %0d images + %0d bytes, package was %0d images",
                                img_in_pkg, px_in_img, bb_pkg));

    // R-12
    a_r12_no_byte_from_nothing : assert property (@(posedge clk) disable iff (!rst_n)
        out_fire |-> sh_left != 0)
        else `G9_FAIL("R-12 router: a core took a byte that no accepted DMA beat supplied");

    // R-13
    a_r13_round_robin : assert property (@(posedge clk) disable iff (!rst_n)
        v_vec != '0 |-> v_vec[exp_core])
        else `G9_FAIL($sformatf("R-13 router: image %0d of the package offered to core(s) %b, expected core %0d",
                                img_in_pkg, v_vec, exp_core));

    // R-14
    a_r14_byte_order : assert property (@(posedge clk) disable iff (!rst_n)
        out_fire && sh_left != 0 |-> fire_byte == sh_data[sh_idx*8 +: 8])
        else `G9_FAIL($sformatf("R-14 router: core %0d got %02h, expected byte %0d of the beat (%02h)",
                                fire_core, fire_byte, sh_idx, sh_data[sh_idx*8 +: 8]));

    // R-15
    a_r15_no_overwrite : assert property (@(posedge clk) disable iff (!rst_n)
        dma_fire |-> sh_left == 0 || (sh_left == 1 && out_fire))
        else `G9_FAIL($sformatf("R-15 router: new DMA beat accepted with %0d bytes of the previous beat still waiting", sh_left));

    //--------------------------------------------------------------------------
    // Covers
    //--------------------------------------------------------------------------
    c_pkg1_done      : cover property (@(posedge clk) disable iff (!rst_n) pkg_end && pkg_size_latched == 1);              // RC-01
    c_pkg2to9_done   : cover property (@(posedge clk) disable iff (!rst_n) pkg_end && pkg_size_latched inside {[2:9]});    // RC-02
    c_pkg10up_done   : cover property (@(posedge clk) disable iff (!rst_n) pkg_end && pkg_size_latched inside {[10:1023]}); // RC-03
    c_pkg1024_done   : cover property (@(posedge clk) disable iff (!rst_n) pkg_end && pkg_size_latched == 1024);           // RC-04
    c_rr_wrap        : cover property (@(posedge clk) disable iff (!rst_n)
                                       out_fire && last_byte_img && !pkg_end && target_accel == ACCEL_IDX_W'(NUM_ACCEL - 1)); // RC-05
    // RC-06: the target core refuses bytes for 64+ cycles in a row while the
    // next core is ready (head-of-line blocking). A short wait does not count:
    // a core normally takes a byte only every second cycle or so, which hit the
    // first, one-cycle version of this cover in every test (Questa, 23 Dec).
    c_target_blocks  : cover property (@(posedge clk) disable iff (!rst_n)
                                       (state && data_reg_valid && !out_ready[target_accel] && (NUM_ACCEL > 1) &&
                                        out_ready[(int'(target_accel) + 1) % NUM_ACCEL]) [*64]);                  // RC-06
    c_carry_beat     : cover property (@(posedge clk) disable iff (!rst_n) pkg_end && dma_fire);                      // RC-07
    c_pkg0_offered   : cover property (@(posedge clk) disable iff (!rst_n) !state && s_axis_tvalid && pkg_size_in == '0); // RC-08
    c_reset_idle     : cover property (@(posedge clk) $fell(rst_n) && $past(!state));                                // RC-09
    c_reset_stream   : cover property (@(posedge clk) $fell(rst_n) && $past(state));                                 // RC-10
    c_img_cnt_1023   : cover property (@(posedge clk) disable iff (!rst_n) state && image_cnt == 1023);               // RC-11

endmodule : g9_router_sva
