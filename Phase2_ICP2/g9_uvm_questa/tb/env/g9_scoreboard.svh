//------------------------------------------------------------------------------
// g9_scoreboard (score check)
//
// For each image a core accepts (pix monitor) it asks the reference model
// for the expected scores and queues them for that core. Each result from
// that core (result monitor) is compared with the front of its queue:
//   PASS   all ten scores equal
//   PASS±1 every score within +-tol (default 1) AND same predicted class;
//          still counted and logged so it can be followed up
//   FAIL   anything else
// It also logs the latency: last pixel accepted -> fc_out_valid.
// On reset the queues are emptied. At the end every queue must be empty.
// The routing check for grade 4 is added later.
//------------------------------------------------------------------------------
`uvm_analysis_imp_decl(_rst)
`uvm_analysis_imp_decl(_pix0)
`uvm_analysis_imp_decl(_pix1)
`uvm_analysis_imp_decl(_res0)
`uvm_analysis_imp_decl(_res1)

typedef struct {
    scores_t     s;
    bit          known;
    time         last_pixel_time;
    int unsigned idx;        // image number since start of test (1, 2, ...)
} g9_expect_t;

class g9_scoreboard extends uvm_component;
    `uvm_component_utils(g9_scoreboard)

    uvm_analysis_imp_rst  #(reset_item,  g9_scoreboard) rst_imp;
    uvm_analysis_imp_pix0 #(image_item,  g9_scoreboard) pix0_imp;
    uvm_analysis_imp_pix1 #(image_item,  g9_scoreboard) pix1_imp;
    uvm_analysis_imp_res0 #(result_item, g9_scoreboard) res0_imp;
    uvm_analysis_imp_res1 #(result_item, g9_scoreboard) res1_imp;

    g9_ref_model m_ref;
    int unsigned tol = 1;

    g9_expect_t exp_q [2][$];

    int unsigned n_images, n_results, n_exact, n_tol, n_fail, n_unknown;
    int unsigned n_pad_err;      // F-CO-06: results with non-zero bytes 10..15
    int unsigned n_resets;       // resets seen (asserted)
    int unsigned last_latency;   // cycles, from the most recent result

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        rst_imp  = new("rst_imp",  this);
        pix0_imp = new("pix0_imp", this);
        pix1_imp = new("pix1_imp", this);
        res0_imp = new("res0_imp", this);
        res1_imp = new("res1_imp", this);
    endfunction

    // Images or results still in flight
    function int unsigned pending();
        return exp_q[0].size() + exp_q[1].size();
    endfunction

    //--------------------------------------------------------------------------
    function void write_rst(reset_item t);
        if (!t.asserted) return;
        n_resets++;
        if (pending() > 0)
            `uvm_info(get_name(), $sformatf("Reset: dropping %0d expected results", pending()), UVM_MEDIUM)
        exp_q[0].delete();
        exp_q[1].delete();
    endfunction

    function void write_pix0(image_item t); add_image(0, t); endfunction
    function void write_pix1(image_item t); add_image(1, t); endfunction
    function void write_res0(result_item t); check_result(0, t); endfunction
    function void write_res1(result_item t); check_result(1, t); endfunction

    //--------------------------------------------------------------------------
    function void add_image(int core, image_item t);
        g9_expect_t e;
        n_images++;
        e.known = (m_ref != null) && m_ref.predict(t.pixels, e.s);
        e.last_pixel_time = t.last_pixel_time;
        e.idx             = n_images;
        exp_q[core].push_back(e);
    endfunction

    function void check_result(int core, result_item r);
        g9_expect_t e;
        bit exact = 1, in_tol = 1;
        n_results++;
        if (exp_q[core].size() == 0) begin
            `uvm_error(get_name(), $sformatf("Core %0d gave a result with no image pending: %s", core, r.convert2string()))
            n_fail++;
            return;
        end
        e = exp_q[core].pop_front();

        // F-CO-06: bytes 10 to 15 of the result must be zero
        if (r.raw[127:80] !== '0) begin
            n_pad_err++;
            `uvm_error(get_name(), $sformatf("F-CO-06 image #%0d: padding bytes 10-15 not zero: %h", e.idx, r.raw[127:80]))
        end

        last_latency = (r.valid_time - e.last_pixel_time) / (CLK_PERIOD_NS * 1ns);
        `uvm_info(get_name(), $sformatf("Image #%0d core %0d latency: %0d cycles from last pixel to fc_out_valid",
                                        e.idx, core, last_latency), UVM_MEDIUM)

        if (!e.known) begin
            `uvm_warning(get_name(), $sformatf("No reference for this image, not checked: %s", r.convert2string()))
            n_unknown++;
            return;
        end
        foreach (e.s[c]) begin
            int d = int'(r.scores[c]) - int'(e.s[c]);
            if (d != 0) exact = 0;
            if (d > int'(tol) || d < -int'(tol)) in_tol = 0;
        end
        if (argmax(r.scores) != argmax(e.s)) in_tol = 0;

        if (exact) begin
            n_exact++;
            `uvm_info(get_name(), $sformatf("PASS image #%0d: %s", e.idx, r.convert2string()), UVM_LOW)
        end else if (in_tol) begin
            n_tol++;
            `uvm_info(get_name(), $sformatf("PASS (within +-%0d) image #%0d\n  DUT: %s\n  REF: %s-> class %0d",
                      tol, e.idx, scores2string(r.scores), scores2string(e.s), argmax(e.s)), UVM_LOW)
        end else begin
            n_fail++;
            `uvm_error(get_name(), $sformatf("MISMATCH image #%0d\n  DUT: %s-> class %0d\n  REF: %s-> class %0d",
                       e.idx, scores2string(r.scores), argmax(r.scores), scores2string(e.s), argmax(e.s)))
        end
    endfunction

    //--------------------------------------------------------------------------
    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (pending() > 0)
            `uvm_error(get_name(), $sformatf("%0d images went in but never gave a result", pending()))
        $display("*****************************************************");
        $display("Images accepted by the core(s): %0d", n_images);
        $display("Results received              : %0d", n_results);
        $display("  exact match                 : %0d", n_exact);
        $display("  within +-%0d, same class     : %0d", tol, n_tol);
        $display("  MISMATCH                    : %0d", n_fail);
        $display("  no reference (not checked) : %0d", n_unknown);
        $display("Padding bytes 10-15 non-zero  : %0d", n_pad_err);
        $display("Resets seen                   : %0d", n_resets);
        $display("*****************************************************");
    endfunction
endclass : g9_scoreboard
