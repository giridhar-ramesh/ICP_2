//------------------------------------------------------------------------------
// g9_cr2_test  (constrained-random round 2, 19 Dec)
//
// g9_cr_test with the round 2 knobs added:
//   K4 input gaps by style and position (pix_driver_cr2)
//   K5 FLATTEN_FIFO_DEPTH per run (set by run_cr2.do / regression_cr2.do)
//   K6 pixel bias toward 0/127/128/129/255, and full-white image pairs
//   plus the latency-under-stalls check and reset-in-flight bins (g9_cr2_coverage)
// Round 1 knobs (spacing, ready, reset) and their coverage work as before.
// Same plusargs as g9_cr_test (+CR_IMAGES, +CR_SCEN, +CR_RST), plus
//   +CR_GAP=<GAP_SHORT|GAP_LONG|GAP_VLONG|GAP_NONE>   one gap style for every image
//------------------------------------------------------------------------------
class g9_cr2_test extends g9_cr_test;
    `uvm_component_utils(g9_cr2_test)

    g9_cr2_coverage m_cr2_cov;
    pix_driver_cr2  m_drv2;
    bit             force_gap = 0;
    g9_gap_style_e  forced_gap;
    int unsigned    n_gap [g9_gap_style_e];
    int unsigned    n_bias, n_pair;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        string s;
        super.build_phase(phase);   // sets pix_driver -> pix_driver_cr ...
        pix_driver::type_id::set_type_override(pix_driver_cr2::get_type());   // ... replaced here
        m_cr2_cov = g9_cr2_coverage::type_id::create("m_cr2_cov", this);
        if ($value$plusargs("CR_GAP=%s", s)) begin
            force_gap = 1;
            forced_gap = forced_gap.first();
            forever begin
                if (forced_gap.name() == s) break;
                if (forced_gap == forced_gap.last()) `uvm_fatal(get_name(), {"Unknown +CR_GAP=", s})
                forced_gap = forced_gap.next();
            end
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        m_cr2_cov.pv = m_cfg.pix_vif[0];
        m_cr2_cov.rv = m_cfg.result_vif[0];
        if (!$cast(m_drv2, m_env.m_pix_agent[0].m_drv))
            `uvm_fatal(get_name(), "Pixel driver is not pix_driver_cr2")
    endfunction

    // Replace about 25% of the pixels by a corner value
    function void bias_pixels(ref image_t px);
        byte unsigned corner [5] = '{8'd0, 8'd127, 8'd128, 8'd129, 8'd255};
        for (int p = 0; p < IMG_PIXELS; p++)
            if ($urandom_range(99) < 25) px[p] = corner[$urandom_range(4)];
    endfunction

    task set_gaps(g9_gap_style_e st, g9_gap_where_e wh, int unsigned ch);
        m_drv2.gap_style  = st;
        m_drv2.gap_where  = wh;
        m_drv2.gap_chance = ch;
    endtask

    virtual task run_traffic();
        g9_cr2_knobs k = g9_cr2_knobs::type_id::create("k");
        image_t px;
        `uvm_info(get_name(), $sformatf("Random test, round 2: %0d images, FLATTEN_FIFO_DEPTH = %0d (seed: see the first line of run.log)",
                                        n_images, depth), UVM_LOW)
        for (int i = 1; i <= n_images; i++) begin
            if (!k.randomize() with {
                if (local::force_scen) scen == local::forced_scen;
                if (local::force_rst) { scen == SC_RESET; rst_target == local::forced_rst; }
                if (local::force_gap) gap_style == local::forced_gap;
            }) `uvm_fatal(get_name(), "Failed to randomize the knobs")
            `uvm_info("CR", $sformatf("image %0d/%0d: %s", i, n_images, k.convert2string()), UVM_LOW)
            n_scen[k.scen]++;
            n_gap[k.gap_style]++;
            m_cr_cov.sample_scen(k.scen, k.rdy_mode);

            // K1
            cycles(k.spacing);
            // K6 pair: a full-white image straight before this one, no gaps
            if (k.pair_mode) begin
                set_gaps(GAP_NONE, GW_ANY, 0);
                send_type(IMG_FULL);
                m_cr2_cov.cg_pair.sample(1);
                n_pair++;
            end
            // K2, K3
            start_ready_pattern(k);
            start_reset(k);
            // K4
            set_gaps(k.gap_style, k.gap_where, k.gap_chance);
            // K6 bias, then send
            if (k.px_bias) begin
                n_bias++;
                if (k.use_mnist) begin
                    if (!m_env.m_known.get_image(k.mnist_name(), px))
                        `uvm_fatal(get_name(), {"Sample not loaded: ", k.mnist_name()})
                end else px = make_image(k.img_type);
                bias_pixels(px);
                send_pixels(px, k.use_mnist ? {k.mnist_name(), "_biased"} : {k.img_type.name(), "_biased"});
            end else if (k.use_mnist) send_sample(k.mnist_name());
            else                      send_type(k.img_type);
        end
        set_gaps(GAP_NONE, GW_ANY, 0);
        wait_background();
    endtask

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        $display("================ g9_cr2_test (round 2) ================");
        foreach (n_gap[g]) $display("  gaps %-10s : %0d images", g.name(), n_gap[g]);
        $display("  biased images     : %0d", n_bias);
        $display("  full-image pairs  : %0d", n_pair);
        $display("=======================================================");
    endfunction
endclass : g9_cr2_test
