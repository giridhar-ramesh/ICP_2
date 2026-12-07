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

class g9_coverage extends uvm_component;
    `uvm_component_utils(g9_coverage)

    uvm_analysis_imp_cov_img #(image_item,  g9_coverage) img_imp;
    uvm_analysis_imp_cov_res #(result_item, g9_coverage) res_imp;

    g9_env_config         m_cfg;
    g9_known_answer_model m_known;     // to recognise real MNIST images

    // State used by the cycle watcher
    int unsigned images_seen, results_seen;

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
        scores_t dummy;
        images_seen++;
        if (m_known != null && m_known.predict(t.pixels, dummy)) cg_image.sample(IC_MNIST);
        else cg_image.sample(classify(t.pixels));
        foreach (t.pixels[p]) cg_pixel.sample(t.pixels[p]);
    endfunction

    //--------------------------------------------------------------------------
    // Result: every score, the winner, and +127 if it ever shows up
    //--------------------------------------------------------------------------
    function void write_cov_res(result_item t);
        results_seen++;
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
        forever begin
            @(pv.mon_cb);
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
                continue;
            end
            rst_prev = 1'b1;

            // Input side
            if (pv.mon_cb.valid === 1'b1 && pv.mon_cb.ready === 1'b1) begin
                if (gap > 0) cg_gap.sample(gap, row_pos(cnt));
                if (stall > 0) cg_stall.sample(stall);
                gap = 0; stall = 0;
                cnt = (cnt == IMG_PIXELS - 1) ? 0 : cnt + 1;
            end else if (pv.mon_cb.valid === 1'b1) begin
                stall++;
            end else if (cnt > 0) begin
                gap++;
            end

            // Output side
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
                 cg_ready.get_inst_coverage() + cg_reset.get_inst_coverage()) / 8.0;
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
        $display("-----------------------------------------------------");
        $display(" Average of the 8     %6.1f %%", total);
        $display(" Score +127 (tracked) %6.1f %%  (not required)", cg_plus127.get_inst_coverage());
        $display("=====================================================");
        $display(" Per-bin detail: Questa menu View > Coverage > Covergroups");
    endfunction
endclass : g9_coverage
