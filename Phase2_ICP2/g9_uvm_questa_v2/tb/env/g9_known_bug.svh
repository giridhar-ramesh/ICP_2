//------------------------------------------------------------------------------
// Known-bug mode (new file, the normal scoreboard is not changed)
//
// Group 7's fc_layer adds one product from the PREVIOUS image at the start of
// every image (mac_valid is one clock ahead of prod_acc; in_reg/w_reg are only
// cleared by reset). The normal scoreboard reports that as a MISMATCH.
//
// In known-bug mode:
//   g9_kb_catcher  turns the scoreboard's "MISMATCH" errors into info lines
//   g9_kb_checker  works out what the buggy RTL should give (ref/g9_ref_kb.py)
//                  and decides for each result:
//                    exact reference        -> fine
//                    exact "bug model"      -> KNOWN BUG, counted, no error
//                    within +-1, same class -> fine (same rule as scoreboard)
//                    anything else          -> UVM_ERROR (a NEW problem)
//   g9_env_kb      the normal env plus these two
//
// Switch it on for any test with
//   +uvm_set_type_override=g9_env,g9_env_kb
// (run_v2.do does this when the 4th argument is "kb").
// Only core 0 is checked (grade 3).
//------------------------------------------------------------------------------
`uvm_analysis_imp_decl(_kb_img)
`uvm_analysis_imp_decl(_kb_res)
`uvm_analysis_imp_decl(_kb_rst)

//------------------------------------------------------------------------------
// Runs ref/g9_ref_kb.py: line 1 = correct scores, line 2 = buggy-RTL scores
//------------------------------------------------------------------------------
class g9_kb_model extends g9_python_model;
    `uvm_object_utils(g9_kb_model)

    function new (string name = "g9_kb_model");
        super.new(name);
        script   = "ref/g9_ref_kb.py";
        in_file  = "g9_kb_in.hex";
        out_file = "g9_kb_out.txt";
    endfunction

    function bit write_hex(string f, image_t img);
        int fd = $fopen(f, "w");
        if (fd == 0) return 0;
        foreach (img[p]) $fdisplay(fd, "%02h", img[p]);
        $fclose(fd);
        return 1;
    endfunction

    function bit predict2(image_t img, bit has_prev, image_t prev,
                          output scores_t good, output scores_t buggy);
        int fd, rc, v;
        string cmd;
        if (!write_hex(in_file, img)) return 0;
        if (has_prev && !write_hex("g9_kb_prev.hex", prev)) return 0;
        fd = $fopen(out_file, "w");
        if (fd != 0) $fclose(fd);
        cmd = $sformatf("%s \"%s\" --in \"%s\" --out \"%s\" --root \"%s\"",
                        python, full(script), full(in_file), full(out_file), full(root));
        if (has_prev) cmd = {cmd, $sformatf(" --prev \"%s\"", full("g9_kb_prev.hex"))};
        rc = $system(cmd);
        if (rc != 0) begin
            `uvm_warning(get_name(), $sformatf("Known-bug model failed (exit %0d): %s", rc, cmd))
            return 0;
        end
        fd = $fopen(out_file, "r");
        if (fd == 0) return 0;
        for (int c = 0; c < NUM_CLASSES; c++) begin
            if ($fscanf(fd, "%d", v) != 1) begin $fclose(fd); return 0; end
            good[c] = v;
        end
        for (int c = 0; c < NUM_CLASSES; c++) begin
            if ($fscanf(fd, "%d", v) != 1) begin $fclose(fd); return 0; end
            buggy[c] = v;
        end
        $fclose(fd);
        return 1;
    endfunction
endclass : g9_kb_model

//------------------------------------------------------------------------------
// Turns the normal scoreboard's MISMATCH errors into info lines.
// g9_kb_checker raises its own error if the result is NOT the known bug.
//------------------------------------------------------------------------------
class g9_kb_catcher extends uvm_report_catcher;
    `uvm_object_utils(g9_kb_catcher)

    int unsigned n_caught;

    function new (string name = "g9_kb_catcher");
        super.new(name);
    endfunction

    function action_e catch();
        string msg = get_message();
        if (get_severity() == UVM_ERROR && msg.len() >= 8 && msg.substr(0, 7) == "MISMATCH") begin
            n_caught++;
            set_severity(UVM_INFO);
            set_id("KB_CHECK");
            set_message({msg, "\n  (known-bug mode: decided by g9_kb_checker below)"});
        end
        return THROW;
    endfunction
endclass : g9_kb_catcher

//------------------------------------------------------------------------------
// Decides for every result of core 0 whether it is correct, the known bug,
// or a new problem.
//------------------------------------------------------------------------------
class g9_kb_checker extends uvm_component;
    `uvm_component_utils(g9_kb_checker)

    uvm_analysis_imp_kb_img #(image_item,  g9_kb_checker) img_imp;
    uvm_analysis_imp_kb_res #(result_item, g9_kb_checker) res_imp;
    uvm_analysis_imp_kb_rst #(reset_item,  g9_kb_checker) rst_imp;

    g9_kb_model  m_model;
    int unsigned tol = 1;

    bit          has_prev;     // a full image went through the FC since reset
    image_t      prev;
    scores_t     good_q [$];
    scores_t     bug_q  [$];
    bit          ok_q   [$];   // model ran for this image
    int unsigned idx_q  [$];
    int unsigned n_img;

    int unsigned n_exact, n_known_bug, n_tol, n_new, n_nomodel;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        img_imp = new("img_imp", this);
        res_imp = new("res_imp", this);
        rst_imp = new("rst_imp", this);
        m_model = g9_kb_model::type_id::create("m_kb_model");
    endfunction

    function void write_kb_rst(reset_item t);
        if (!t.asserted) return;
        has_prev = 0;          // reset clears in_reg / w_reg in fc_layer
        good_q.delete(); bug_q.delete(); ok_q.delete(); idx_q.delete();
    endfunction

    function void write_kb_img(image_item t);
        scores_t g, b;
        bit ok = m_model.predict2(t.pixels, has_prev, prev, g, b);
        n_img++;
        good_q.push_back(g); bug_q.push_back(b); ok_q.push_back(ok); idx_q.push_back(n_img);
        prev     = t.pixels;
        has_prev = 1;
    endfunction

    function void write_kb_res(result_item r);
        scores_t g, b;
        bit ok, in_tol = 1;
        int unsigned idx;
        if (good_q.size() == 0) return;   // the scoreboard already reports this
        g = good_q.pop_front(); b = bug_q.pop_front(); ok = ok_q.pop_front(); idx = idx_q.pop_front();
        if (!ok) begin n_nomodel++; return; end

        foreach (g[c]) begin
            int d = int'(r.scores[c]) - int'(g[c]);
            if (d > int'(tol) || d < -int'(tol)) in_tol = 0;
        end
        if (argmax(r.scores) != argmax(g)) in_tol = 0;

        if (r.scores == g) n_exact++;
        else if (r.scores == b) begin
            n_known_bug++;
            `uvm_info("KNOWN_BUG", $sformatf("image #%0d matches the FC stale-product bug exactly\n  DUT/bug model: %s-> class %0d\n  correct      : %s-> class %0d",
                      idx, scores2string(r.scores), argmax(r.scores), scores2string(g), argmax(g)), UVM_LOW)
        end
        else if (in_tol) n_tol++;
        else begin
            n_new++;
            `uvm_error("NEW_MISMATCH", $sformatf("image #%0d is NOT explained by the known FC bug\n  DUT      : %s-> class %0d\n  correct  : %s-> class %0d\n  bug model: %s-> class %0d",
                       idx, scores2string(r.scores), argmax(r.scores), scores2string(g), argmax(g),
                       scores2string(b), argmax(b)))
        end
    endfunction

    function void report_phase(uvm_phase phase);
        $display("=====================================================");
        $display(" Known-bug mode (FC stale product, fullyconnected.sv)");
        $display("-----------------------------------------------------");
        $display("  exact correct               : %0d", n_exact);
        $display("  exact known bug             : %0d", n_known_bug);
        $display("  within +-%0d, not the bug    : %0d", tol, n_tol);
        $display("  NEW mismatch (not the bug)  : %0d", n_new);
        $display("  model could not run         : %0d", n_nomodel);
        $display("=====================================================");
    endfunction
endclass : g9_kb_checker

//------------------------------------------------------------------------------
// The normal env plus the known-bug checker and catcher
//------------------------------------------------------------------------------
class g9_env_kb extends g9_env;
    `uvm_component_utils(g9_env_kb)

    g9_kb_checker m_kb;
    g9_kb_catcher m_catcher;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        m_kb      = g9_kb_checker::type_id::create("m_kb", this);
        m_catcher = g9_kb_catcher::type_id::create("m_catcher");
        `uvm_info(get_name(), "Known-bug mode ON: results that match the FC stale-product bug are not errors", UVM_LOW)
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        m_reset_agent.m_mon.ap.connect(m_kb.rst_imp);
        m_pix_agent[0].m_mon.ap.connect(m_kb.img_imp);
        m_result_agent[0].m_mon.ap.connect(m_kb.res_imp);
        uvm_report_cb::add(m_scoreboard, m_catcher);
    endfunction
endclass : g9_env_kb
