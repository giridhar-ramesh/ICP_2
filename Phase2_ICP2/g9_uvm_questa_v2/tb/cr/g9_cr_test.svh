//------------------------------------------------------------------------------
// g9_cr_test  (constrained-random round 1, 18 Dec)
//
// Sends N images (30..60, from the seed). Before each image the knobs are
// randomized: the scenario, the spacing before it, the fc_out_ready pattern
// that starts with it, an optional reset aimed at an FSM state or stall,
// and the image itself. One log line per image says what was picked.
//
// Checking is the normal bench: scoreboard + Python model, known-bug mode
// (run with "kb"), and all the bound assertions.
//
// Plusargs (all optional):
//   +CR_IMAGES=<n>        number of images (default: random 30..60)
//   +CR_SCEN=<name>       force one scenario for every image, e.g. SC_RESET
//   +CR_RST=<name>        force one reset target, e.g. CR_RST_FC_WAIT
//                         (also forces the reset scenario)
//
// Step checks from the plan:
//   step 1:  +CR_IMAGES=1
//   step 2:  +CR_IMAGES=10
//   step 3:  +CR_IMAGES=20 +CR_RST=CR_RST_FC_WAIT
//------------------------------------------------------------------------------
class g9_cr_test extends g9_base_test;
    `uvm_component_utils(g9_cr_test)

    virtual g9_probe_if probe;
    g9_cr_coverage      m_cr_cov;
    int unsigned        n_images;
    int unsigned        depth = 128;

    // Forced values from plusargs
    bit                 force_scen = 0;
    g9_scen_e           forced_scen;
    bit                 force_rst = 0;
    g9_rst_target_e     forced_rst;

    // Background sequences still running
    ready_burst_seq     m_rdy;
    reset_state_seq     m_rst;

    // Counts for the end-of-test summary
    int unsigned        n_scen [g9_scen_e];
    int unsigned        n_rst_asked, n_rst_fired;

    function new (string name, uvm_component parent);
        super.new(name, parent);
        // random runs can hold ready low 3 x 30000 cycles
        drain_timeout_cycles = 200000;
    endfunction

    function void build_phase(uvm_phase phase);
        string s;
        // Driver that drops the rest of an image on any reset (see pix_driver_cr)
        pix_driver::type_id::set_type_override(pix_driver_cr::get_type());
        super.build_phase(phase);
        if (!uvm_config_db #(virtual g9_probe_if)::get(this, "", "probe_vif", probe))
            `uvm_fatal(get_name(), "No probe_vif in config db: run with tb_top_cr (run_cr.do)")
        void'(uvm_config_db #(int unsigned)::get(this, "", "flatten_depth", depth));
        m_cr_cov = g9_cr_coverage::type_id::create("m_cr_cov", this);

        if (!$value$plusargs("CR_IMAGES=%d", n_images))
            if (!std::randomize(n_images) with { n_images inside {[30:60]}; })
                `uvm_fatal(get_name(), "Failed to pick the number of images")
        if ($value$plusargs("CR_SCEN=%s", s)) begin
            force_scen = 1;
            if (!str2scen(s, forced_scen)) `uvm_fatal(get_name(), {"Unknown +CR_SCEN=", s})
        end
        if ($value$plusargs("CR_RST=%s", s)) begin
            force_rst = 1;
            if (!str2rst(s, forced_rst)) `uvm_fatal(get_name(), {"Unknown +CR_RST=", s})
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        m_cr_cov.pv    = m_cfg.pix_vif[0];
        m_cr_cov.rv    = m_cfg.result_vif[0];
    endfunction

    virtual task run_traffic();
        g9_cr_knobs k = g9_cr_knobs::type_id::create("k");
        `uvm_info(get_name(), $sformatf("Random test: %0d images, FLATTEN_FIFO_DEPTH = %0d (seed: see the first line of run.log)",
                                        n_images, depth), UVM_LOW)
        for (int i = 1; i <= n_images; i++) begin
            if (!k.randomize() with {
                if (local::force_scen) scen == local::forced_scen;
                if (local::force_rst) { scen == SC_RESET; rst_target == local::forced_rst; }
            }) `uvm_fatal(get_name(), "Failed to randomize the knobs")
            `uvm_info("CR", $sformatf("image %0d/%0d: %s", i, n_images, k.convert2string()), UVM_LOW)
            n_scen[k.scen]++;
            m_cr_cov.sample_scen(k.scen, k.rdy_mode);

            // K1: idle cycles before this image
            cycles(k.spacing);
            // K2: ready pattern, unless the last one is still running
            start_ready_pattern(k);
            // K3: reset aimed at a state, unless one is still waiting
            start_reset(k);
            // The image (send returns when its last pixel is taken, or on reset)
            if (k.use_mnist) send_sample(k.mnist_name(), k.gap_pct);
            else             send_type(k.img_type, k.gap_pct);
        end

        // Let the last background sequences finish before draining
        wait_background();
    endtask

    task start_ready_pattern(g9_cr_knobs k);
        if (m_rdy != null && !m_rdy.done) begin
            `uvm_info("CR", "  ready pattern of an earlier image still running, keeping it", UVM_MEDIUM)
            return;
        end
        m_rdy = ready_burst_seq::type_id::create("rdy");
        m_rdy.rdy_mode    = k.rdy_mode;
        m_rdy.low_pct     = k.low_pct;
        m_rdy.rand_len    = k.rand_len;
        m_rdy.burst_low   = k.burst_low;
        m_rdy.burst_high  = k.burst_high;
        m_rdy.burst_count = k.burst_count;
        fork
            m_rdy.start(m_env.m_result_agent[0].m_sqr);
        join_none
    endtask

    task start_reset(g9_cr_knobs k);
        if (k.rst_target == CR_RST_NONE) return;
        if (m_rst != null && !m_rst.done) begin
            `uvm_info("CR", "  a reset from an earlier image is still waiting, no second one", UVM_MEDIUM)
            return;
        end
        n_rst_asked++;
        m_rst = reset_state_seq::type_id::create("rst_state");
        m_rst.probe  = probe;
        m_rst.target = k.rst_target;
        m_rst.offset = k.rst_offset;
        m_rst.length = k.rst_len;
        m_rst.twice  = k.rst_twice;
        m_rst.gap    = k.rst_gap;
        fork
            begin
                reset_state_seq r = m_rst;
                r.start(m_env.m_reset_agent.m_sqr);
                if (r.fired) n_rst_fired++;
            end
        join_none
    endtask

    task wait_background();
        int unsigned n = 0;
        while (((m_rdy != null && !m_rdy.done) || (m_rst != null && !m_rst.done)) && n < 200000) begin
            cycles(1);
            n++;
        end
        // a reset may have hit after the last image: nothing left to wait for then
        cycles(20);
    endtask

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        $display("");
        $display("================ g9_cr_test summary ================");
        $display("  CR images           : %0d", n_images);
        $display("  FLATTEN_FIFO_DEPTH  : %0d", depth);
        foreach (n_scen[s]) $display("  scenario %-11s: %0d", s.name(), n_scen[s]);
        $display("  resets asked / fired: %0d / %0d", n_rst_asked, n_rst_fired);
        $display("=====================================================");
    endfunction

    function bit str2scen(string s, output g9_scen_e e);
        e = e.first();
        forever begin
            if (e.name() == s) return 1;
            if (e == e.last()) return 0;
            e = e.next();
        end
    endfunction

    function bit str2rst(string s, output g9_rst_target_e e);
        e = e.first();
        forever begin
            if (e.name() == s) return 1;
            if (e == e.last()) return 0;
            e = e.next();
        end
    endfunction
endclass : g9_cr_test
