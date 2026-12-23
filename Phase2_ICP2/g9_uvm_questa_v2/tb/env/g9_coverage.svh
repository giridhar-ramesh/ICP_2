//------------------------------------------------------------------------------
// g9_coverage: functional coverage collector (V-plan v2 section 4, grade 3)
//
// Gets every accepted image (pix monitor) and every result (result monitor)
// through analysis ports, and also watches the pix and result interfaces
// cycle by cycle for gaps, stalls, ready-low periods and resets.
//
// Covergroups
//   cg_image    image type, incl. MNIST and impulse at corner / edge / middle
//   cg_pixel    pixel value bins: 0, 1-127, 128, 129-254, 255
//   cg_score    each of the 10 scores: -128, negative, 0, positive
//   cg_winner   each class as the predicted class at least once
//   cg_plus127  a score of +127 (tracked only, not required by the V-plan)
//   cg_gap      input gaps from the TB (short / long) at row start / middle / end
//   cg_stall    core holding s_axis_tready low while a pixel waits (short / long)
//   cg_ready    fc_out_ready low periods (short / long / very long), with and
//               without a result waiting
//   cg_reset    reset during pixel input, during computation, while a result
//               waits, or with the core idle
//   cg_prev_cur previous image type x current image type ("first after reset"
//               is its own previous type), and the same image sent twice in a
//               row (F-CO-02, F-CO-03, F-CO-11: the axis the FC bug lived on)
//   cg_overlap  what the core is doing when the first pixel of an image goes
//               in: still computing the previous image, holding its result,
//               idle, or first image after reset (F-CO-15)
<<<<<<< HEAD
//   cg_latency  last pixel -> fc_out_valid in clock edges, from the monitors'
//               time stamps (same pairing as the scoreboard): exactly 392 (the
//               spec's 391, counted the way our monitors count) or longer; and
//               whether an earlier result was still not taken when the last
//               pixel went in (F-CO-12, F-CO-13). At depth 128 the longest seen
//               is 707: the core stops taking pixels while a result waits, so
//               the wait moves to the input, not into this number.
=======
//   cg_latency  last pixel -> fc_out_valid in clock edges: exactly 392 (the
//               spec's 391, counted the way our monitors count), longer, and
//               very long; and whether an earlier image was still computing
//               when the last pixel went in (F-CO-12, F-CO-13)
>>>>>>> 874556d6fa7232af6d4ec0163ffe0f81a39b1fbe
// A table with the coverage of each group is printed at the end of the test.
//------------------------------------------------------------------------------
`uvm_analysis_imp_decl(_cov_img)
`uvm_analysis_imp_decl(_cov_res)

typedef enum {
    IC_MNIST, IC_ZERO, IC_FULL, IC_IMP_CORNER, IC_IMP_EDGE, IC_IMP_MIDDLE,
    IC_STRIPES, IC_CHECKER, IC_SPARSE, IC_RANDOM
} img_class_e;

typedef enum { RST_IDLE, RST_DURING_INPUT, RST_DURING_COMPUTE, RST_RESULT_WAITING } rst_case_e;
typedef enum { ROW_START, ROW_MIDDLE, ROW_END } row_pos_e;
// Image types grouped for cg_prev_cur: the FC bug carried part of the previous
// image into the next one, so what matters is how much energy each one has
typedef enum { PB_FIRST, PB_ZERO, PB_FULL, PB_MNIST, PB_OTHER } img_bucket_e;
typedef enum { OV_FIRST, OV_COMPUTING, OV_RESULT_WAITING, OV_IDLE } overlap_e;

class g9_coverage extends uvm_component;
    `uvm_component_utils(g9_coverage)

    uvm_analysis_imp_cov_img #(image_item,  g9_coverage) img_imp;
    uvm_analysis_imp_cov_res #(result_item, g9_coverage) res_imp;

    g9_env_config         m_cfg;
    g9_known_answer_model m_known;     // to recognise real MNIST images

    // State used by the cycle watcher
    int unsigned images_seen, results_seen;

    // cg_prev_cur: previous image (cleared by reset)
    img_bucket_e prev_bucket = PB_FIRST;
    image_t      prev_pixels;

    // cg_latency: clock edges from the last pixel to fc_out_valid. The spec's
    // 391 cycles is 392 edges counted from the edge the last pixel is taken
    // on, the same convention as A-CO-04 (LAT_EDGES in g9_core_sva).
    localparam int unsigned LAT_EDGES = 392;
    int unsigned lat_min = '1, lat_max = 0;
<<<<<<< HEAD
    time         lat_lp_q   [$];   // last-pixel time of each image without a result yet
    bit          lat_wait_q [$];   // was an earlier result still not taken then?
    int unsigned lat_img_q  [$];   // image number, for the log
=======
>>>>>>> 874556d6fa7232af6d4ec0163ffe0f81a39b1fbe

    // Sampled values (covergroups read these through their sample arguments)
    //--------------------------------------------------------------------------
    covergroup cg_image with function sample(img_class_e c);
        option.per_instance = 1;
        cp_type : coverpoint c;
    endgroup

    covergroup cg_pixel with function sample(bit [7:0] p);
        option.per_instance = 1;
        cp_value : coverpoint p {
            bins zero = {0};
            bins low  = {[1:127]};
            bins mid  = {128};          // becomes exactly 0 after uint8 -> int8
            bins high = {[129:254]};
            bins max  = {255};
        }
    endgroup

    covergroup cg_score with function sample(int unsigned cls, byte signed s);
        option.per_instance = 1;
        cp_class : coverpoint cls { bins c[] = {[0:NUM_CLASSES-1]}; }
        cp_value : coverpoint s {
            bins clamp_min = {-128};
            bins negative  = {[-127:-1]};
            bins zero      = {0};
            bins positive  = {[1:127]};
        }
        x_class_value : cross cp_class, cp_value;
    endgroup

    covergroup cg_winner with function sample(int unsigned w);
        option.per_instance = 1;
        cp_winner : coverpoint w { bins c[] = {[0:NUM_CLASSES-1]}; }
    endgroup

    // Tracked only (V-plan: +127 not required). Weight 0 keeps it out of
    // the merged total in the regression report.
    covergroup cg_plus127 with function sample(int unsigned cls);
        option.per_instance = 1;
        option.weight       = 0;
        type_option.weight  = 0;
        cp_class : coverpoint cls { bins c[] = {[0:NUM_CLASSES-1]}; }
    endgroup

    covergroup cg_gap with function sample(int unsigned len, row_pos_e pos);
        option.per_instance = 1;
        cp_len : coverpoint len {
            bins short_gap = {[1:3]};
            bins long_gap  = {[4:$]};
        }
        cp_pos : coverpoint pos;
        x_len_pos : cross cp_len, cp_pos;
    endgroup

    covergroup cg_stall with function sample(int unsigned len);
        option.per_instance = 1;
        cp_len : coverpoint len {
            bins short_stall = {[1:3]};
            bins long_stall  = {[4:999]};
            bins very_long   = {[1000:$]};
        }
    endgroup

    covergroup cg_ready with function sample(int unsigned len, bit result_waiting);
        option.per_instance = 1;
        cp_len : coverpoint len {
            bins short_low = {[1:10]};
            bins long_low  = {[11:999]};
            bins very_long = {[1000:$]};
        }
        cp_waiting : coverpoint result_waiting;
        x_len_waiting : cross cp_len, cp_waiting;
    endgroup

    covergroup cg_reset with function sample(rst_case_e c);
        option.per_instance = 1;
        cp_case : coverpoint c;
    endgroup

    covergroup cg_prev_cur with function sample(img_bucket_e prev, img_bucket_e cur, bit same);
        option.per_instance = 1;
        cp_prev : coverpoint prev;
        cp_cur  : coverpoint cur {
            ignore_bins first = {PB_FIRST};      // the current image is never "first"
        }
        x_prev_cur : cross cp_prev, cp_cur;
        cp_same : coverpoint same {
            bins different = {0};
            bins repeated  = {1};               // identical pixels to the image before
        }
    endgroup

    covergroup cg_overlap with function sample(overlap_e o);
        option.per_instance = 1;
        cp_when : coverpoint o;
    endgroup

    covergroup cg_latency with function sample(int unsigned lat, bit busy_ahead);
        option.per_instance = 1;
        cp_lat : coverpoint lat {
<<<<<<< HEAD
            bins exact  = {LAT_EDGES};
            bins longer = {[LAT_EDGES+1:$]};
        }
        cp_ahead : coverpoint busy_ahead {
            bins alone        = {0};
            bins prev_waiting = {1};             // an earlier result was not taken yet
=======
            bins exact     = {LAT_EDGES};
            bins longer    = {[LAT_EDGES+1:999]};
            bins very_long = {[1000:$]};
        }
        cp_ahead : coverpoint busy_ahead {
            bins alone       = {0};
            bins behind_other = {1};             // an earlier image was still computing
>>>>>>> 874556d6fa7232af6d4ec0163ffe0f81a39b1fbe
        }
    endgroup

    //--------------------------------------------------------------------------
    function new (string name, uvm_component parent);
        super.new(name, parent);
        cg_image   = new();
        cg_pixel   = new();
        cg_score   = new();
        cg_winner  = new();
        cg_plus127 = new();
        cg_gap     = new();
        cg_stall   = new();
        cg_ready   = new();
        cg_reset   = new();
        cg_prev_cur = new();
        cg_overlap  = new();
        cg_latency  = new();
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        img_imp = new("img_imp", this);
        res_imp = new("res_imp", this);
    endfunction

    //--------------------------------------------------------------------------
    // Accepted image: type and every pixel value
    //--------------------------------------------------------------------------
    function void write_cov_img(image_item t);
        scores_t     dummy;
        img_class_e  c;
        img_bucket_e b;
        images_seen++;
        if (m_known != null && m_known.predict(t.pixels, dummy)) c = IC_MNIST;
        else c = classify(t.pixels);
        cg_image.sample(c);
        foreach (t.pixels[p]) cg_pixel.sample(t.pixels[p]);
        // previous x current image
        case (c)
            IC_ZERO  : b = PB_ZERO;
            IC_FULL  : b = PB_FULL;
            IC_MNIST : b = PB_MNIST;
            default  : b = PB_OTHER;
        endcase
        cg_prev_cur.sample(prev_bucket, b, (prev_bucket != PB_FIRST) && (t.pixels == prev_pixels));
        prev_bucket = b;
        prev_pixels = t.pixels;
<<<<<<< HEAD
        // latency: remember when this image's last pixel went in
        lat_lp_q.push_back(t.last_pixel_time);
        lat_wait_q.push_back(images_seen - 1 > results_seen);
        lat_img_q.push_back(images_seen);
=======
>>>>>>> 874556d6fa7232af6d4ec0163ffe0f81a39b1fbe
    endfunction

    //--------------------------------------------------------------------------
    // Result: every score, the winner, and +127 if it ever shows up
    //--------------------------------------------------------------------------
    function void write_cov_res(result_item t);
        results_seen++;
        if (lat_lp_q.size() > 0) begin
            int unsigned lat  = (t.valid_time - lat_lp_q.pop_front()) / (CLK_PERIOD_NS * 1ns);
            bit          wait_= lat_wait_q.pop_front();
            int unsigned img  = lat_img_q.pop_front();
            cg_latency.sample(lat, wait_);
            if (lat < lat_min) lat_min = lat;
            if (lat > lat_max) lat_max = lat;
            if (lat < LAT_EDGES)
                `uvm_warning(get_name(), $sformatf("Image %0d since reset: result valid only %0d edges after its last pixel (expected >= %0d)",
                                                   img, lat, LAT_EDGES))
        end
        foreach (t.scores[c]) begin
            cg_score.sample(c, t.scores[c]);
            if (t.scores[c] == 127) cg_plus127.sample(c);
        end
        cg_winner.sample(argmax(t.scores));
    endfunction

    //--------------------------------------------------------------------------
    // Image type from the pixels themselves
    //--------------------------------------------------------------------------
    function img_class_e classify(image_t img);
        int unsigned zeros = 0, fulls = 0, last_nz = 0;
        bit rows = 1, cols = 1, chk = 1;
        foreach (img[p]) begin
            int unsigned r = p / IMG_W, c = p % IMG_W;
            if (img[p] == 0) zeros++; else last_nz = p;
            if (img[p] == 255) fulls++;
            if (img[p] != ((r % 2)       ? 8'd255 : 8'd0)) rows = 0;
            if (img[p] != ((c % 2)       ? 8'd255 : 8'd0)) cols = 0;
            if (img[p] != (((r + c) % 2) ? 8'd255 : 8'd0)) chk  = 0;
        end
        if (zeros == IMG_PIXELS) return IC_ZERO;
        if (fulls == IMG_PIXELS) return IC_FULL;
        if (zeros == IMG_PIXELS - 1) begin
            int unsigned r = last_nz / IMG_W, c = last_nz % IMG_W;
            bit on_r = (r == 0 || r == IMG_W-1), on_c = (c == 0 || c == IMG_W-1);
            if (on_r && on_c) return IC_IMP_CORNER;
            if (on_r || on_c) return IC_IMP_EDGE;
            return IC_IMP_MIDDLE;
        end
        if (rows || cols) return IC_STRIPES;
        if (chk)          return IC_CHECKER;
        if (zeros * 10 >= IMG_PIXELS * 6) return IC_SPARSE;
        return IC_RANDOM;
    endfunction

    function row_pos_e row_pos(int unsigned pix_index);
        int unsigned c = pix_index % IMG_W;
        if (c <= 2)         return ROW_START;
        if (c >= IMG_W - 3) return ROW_END;
        return ROW_MIDDLE;
    endfunction

    //--------------------------------------------------------------------------
    // Cycle watcher: gaps, stalls, ready-low periods and resets
    //--------------------------------------------------------------------------
    task run_phase(uvm_phase phase);
        virtual pix_if    pv = m_cfg.pix_vif[0];
        virtual result_if rv = m_cfg.result_vif[0];
        int unsigned cnt = 0;        // pixels of the current image accepted so far
        int unsigned gap = 0;        // cycles with tvalid low inside an image
        int unsigned stall = 0;      // cycles tvalid high but tready low
        int unsigned rlow = 0;       // cycles fc_out_ready low
        bit          waited = 0;     // a result was waiting during that low period
        bit          rst_prev = 1'b1;
        // cg_overlap / cg_latency
        longint unsigned cyc = 0;            // clock edges since the test started
        longint unsigned lp_cyc [$];         // edge of each last pixel, result not yet valid
<<<<<<< HEAD
=======
        bit              lp_ahead [$];       // was an earlier image still computing then?
>>>>>>> 874556d6fa7232af6d4ec0163ffe0f81a39b1fbe
        int unsigned     imgs_since_rst = 0; // images started since the last reset
        bit              v_prev = 0, hs_prev = 0;
        forever begin
            @(pv.mon_cb);
            cyc++;
            // Reset: classify the moment it hits, then clear everything
            if (pv.mon_cb.rst_n !== 1'b1) begin
                if (rst_prev === 1'b1) begin
                    rst_case_e rc;
                    if (cnt > 0)                        rc = RST_DURING_INPUT;
                    else if (rv.mon_cb.valid === 1'b1)  rc = RST_RESULT_WAITING;
                    else if (images_seen > results_seen) rc = RST_DURING_COMPUTE;
                    else                                rc = RST_IDLE;
                    cg_reset.sample(rc);
                    `uvm_info(get_name(), $sformatf("Reset case: %s", rc.name()), UVM_MEDIUM)
                end
                rst_prev = 1'b0;
                cnt = 0; gap = 0; stall = 0; rlow = 0; waited = 0;
                images_seen = 0; results_seen = 0;
                prev_bucket = PB_FIRST;
<<<<<<< HEAD
                lp_cyc.delete();
                lat_lp_q.delete(); lat_wait_q.delete(); lat_img_q.delete();
=======
                lp_cyc.delete(); lp_ahead.delete();
>>>>>>> 874556d6fa7232af6d4ec0163ffe0f81a39b1fbe
                imgs_since_rst = 0; v_prev = 0; hs_prev = 0;
                continue;
            end
            rst_prev = 1'b1;

            // Input side
            if (pv.mon_cb.valid === 1'b1 && pv.mon_cb.ready === 1'b1) begin
                // First pixel of an image: what is the core doing?
                if (cnt == 0) begin
                    overlap_e o;
                    if (imgs_since_rst == 0)           o = OV_FIRST;
                    else if (lp_cyc.size() > 0)        o = OV_COMPUTING;
                    else if (rv.mon_cb.valid === 1'b1) o = OV_RESULT_WAITING;
                    else                               o = OV_IDLE;
                    cg_overlap.sample(o);
                    imgs_since_rst++;
                end
<<<<<<< HEAD
                // Last pixel: the image is now computing (for cg_overlap)
                if (cnt == IMG_PIXELS - 1) lp_cyc.push_back(cyc);
=======
                // Last pixel: start the latency count
                if (cnt == IMG_PIXELS - 1) begin
                    lp_ahead.push_back(lp_cyc.size() > 0);
                    lp_cyc.push_back(cyc);
                end
>>>>>>> 874556d6fa7232af6d4ec0163ffe0f81a39b1fbe
                if (gap > 0) cg_gap.sample(gap, row_pos(cnt));
                if (stall > 0) cg_stall.sample(stall);
                gap = 0; stall = 0;
                cnt = (cnt == IMG_PIXELS - 1) ? 0 : cnt + 1;
            end else if (pv.mon_cb.valid === 1'b1) begin
                stall++;
            end else if (cnt > 0) begin
                gap++;
            end

            // Output side: a new result is valid on its first cycle, or on the
            // cycle after the previous one was taken if valid stays high
<<<<<<< HEAD
            if (rv.mon_cb.valid === 1'b1 && (!v_prev || hs_prev) && lp_cyc.size() > 0)
                void'(lp_cyc.pop_front());
=======
            if (rv.mon_cb.valid === 1'b1 && (!v_prev || hs_prev) && lp_cyc.size() > 0) begin
                int unsigned lat = int'(cyc - lp_cyc.pop_front());
                cg_latency.sample(lat, lp_ahead.pop_front());
                if (lat < lat_min) lat_min = lat;
                if (lat > lat_max) lat_max = lat;
            end
>>>>>>> 874556d6fa7232af6d4ec0163ffe0f81a39b1fbe
            v_prev  = (rv.mon_cb.valid === 1'b1);
            hs_prev = (rv.mon_cb.valid === 1'b1) && (rv.mon_cb.ready === 1'b1);

            if (rv.mon_cb.ready !== 1'b1) begin
                rlow++;
                if (rv.mon_cb.valid === 1'b1) waited = 1;
            end else if (rlow > 0) begin
                cg_ready.sample(rlow, waited);
                rlow = 0; waited = 0;
            end
        end
    endtask

    //--------------------------------------------------------------------------
    // Report
    //--------------------------------------------------------------------------
    function void report_phase(uvm_phase phase);
        real total;
        total = (cg_image.get_inst_coverage() + cg_pixel.get_inst_coverage() +
                 cg_score.get_inst_coverage() + cg_winner.get_inst_coverage() +
                 cg_gap.get_inst_coverage()   + cg_stall.get_inst_coverage() +
                 cg_ready.get_inst_coverage() + cg_reset.get_inst_coverage() +
                 cg_prev_cur.get_inst_coverage() + cg_overlap.get_inst_coverage() +
                 cg_latency.get_inst_coverage()) / 11.0;
        $display("=====================================================");
        $display(" Functional coverage (V-plan v2 section 4) - this test");
        $display("-----------------------------------------------------");
        $display(" Image types          %6.1f %%", cg_image.get_inst_coverage());
        $display(" Pixel values         %6.1f %%", cg_pixel.get_inst_coverage());
        $display(" Scores (class x bin) %6.1f %%", cg_score.get_inst_coverage());
        $display(" Winner class         %6.1f %%", cg_winner.get_inst_coverage());
        $display(" Input gaps x row pos %6.1f %%", cg_gap.get_inst_coverage());
        $display(" Core input stalls    %6.1f %%", cg_stall.get_inst_coverage());
        $display(" Ready-low periods    %6.1f %%", cg_ready.get_inst_coverage());
        $display(" Reset cases          %6.1f %%", cg_reset.get_inst_coverage());
        $display(" Previous x current   %6.1f %%", cg_prev_cur.get_inst_coverage());
        $display(" Image start overlap  %6.1f %%", cg_overlap.get_inst_coverage());
        $display(" Latency              %6.1f %%", cg_latency.get_inst_coverage());
        if (lat_max > 0)
            $display("   (latency seen: %0d .. %0d edges, exact bin = %0d)", lat_min, lat_max, LAT_EDGES);
        $display("-----------------------------------------------------");
        $display(" Average of the 11    %6.1f %%", total);
        $display(" Score +127 (tracked) %6.1f %%  (not required)", cg_plus127.get_inst_coverage());
        $display("=====================================================");
        $display(" Per-bin detail: Questa menu View > Coverage > Covergroups");
    endfunction
endclass : g9_coverage