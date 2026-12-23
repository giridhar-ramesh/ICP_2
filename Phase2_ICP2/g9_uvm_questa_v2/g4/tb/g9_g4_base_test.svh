//------------------------------------------------------------------------------
// g9_g4_base_test (grade 4)
//
// Every grade 4 test extends this one. Same flow as the grade 3 base test:
// reset, check the DUT comes out of reset correctly, run_traffic(), drain.
// It builds g9_g4_env instead of g9_env and fetches NUM_ACCEL pix/result
// interfaces plus the DMA interface from tb_top_g4.
//
// Helpers for the tests:
//   send_package(images, ...)   one package on the DMA stream (blocking)
//   set_core_ready(core, ...)   fc_out_ready pattern on one core (background)
//   wait_router_idle()          until busy is low and the router model has
//                               delivered every pixel
//   sample(nm), make_image(t)   images (from grade 3)
//   watch_dma()                 background watcher of the DMA side and busy
//                               (gaps, busy edges, bytes per busy period);
//                               stop it with w_stop = 1
//------------------------------------------------------------------------------
class g9_g4_base_test extends g9_base_test;
    `uvm_component_utils(g9_g4_base_test)

    g9_g4_env_config m_g4cfg;
    g9_g4_env        m_g4env;
    int unsigned     idle_timeout_cycles = 200000;

    // What watch_dma() saw
    bit              w_stop;
    int unsigned     w_gap_cyc;          // cycles with busy high and tvalid low
    int unsigned     w_rise, w_fall;     // busy edges
    int unsigned     w_period_px [$];    // link bytes in each busy period (one per fall)
    int unsigned     w_fall_lag  [$];    // cycles from the last link byte to busy low
    int unsigned     w_pending   [$];    // images still computing when busy fell
    int unsigned     w_low       [$];    // busy-low cycles before each rise (after a fall)

    function new (string name, uvm_component parent);
        super.new(name, parent);
        drain_timeout_cycles = 200000;
    endfunction

    function void build_phase(uvm_phase phase);
        int unsigned n;
        // Skip g9_base_test::build_phase (it builds the grade 3 env)
        uvm_test::build_phase(phase);
        m_g4cfg = g9_g4_env_config::type_id::create("m_cfg");
        m_cfg   = m_g4cfg;
        if (uvm_config_db #(int unsigned)::get(this, "", "num_cores", n)) m_cfg.num_cores = n;
        if (!uvm_config_db #(virtual clk_rst_if)::get(this, "", "clk_rst_vif", m_cfg.clk_rst_vif))
            `uvm_fatal(get_name(), "No clk_rst_vif from tb_top_g4")
        if (!uvm_config_db #(virtual dma_if)::get(this, "", "dma_vif", m_g4cfg.dma_vif))
            `uvm_fatal(get_name(), "No dma_vif from tb_top_g4")
        for (int k = 0; k < m_cfg.num_cores; k++) begin
            if (!uvm_config_db #(virtual pix_if)::get(this, "", $sformatf("pix_vif%0d", k), m_cfg.pix_vif[k]))
                `uvm_fatal(get_name(), $sformatf("No pix_vif%0d from tb_top_g4", k))
            if (!uvm_config_db #(virtual result_if)::get(this, "", $sformatf("result_vif%0d", k), m_cfg.result_vif[k]))
                `uvm_fatal(get_name(), $sformatf("No result_vif%0d from tb_top_g4", k))
        end
        uvm_config_db #(g9_env_config)::set(this, "m_env", "env_cfg", m_cfg);
        m_g4env = g9_g4_env::type_id::create("m_env", this);
        m_env   = m_g4env;
        `uvm_info(get_name(), $sformatf("Grade 4 bench: %0d cores", m_cfg.num_cores), UVM_LOW)
    endfunction

    task run_phase(uvm_phase phase);
        phase.raise_objection(this);
        do_reset(0, 10);
        check_after_reset();
        run_traffic();
        drain();
        repeat (20) @(m_cfg.clk_rst_vif.mon_cb);
        phase.drop_objection(this);
    endtask

    //--------------------------------------------------------------------------
    // After reset: every core raises s_axis_tready (grade 3 check, per core),
    // the router is idle (busy low) and does not take DMA beats
    //--------------------------------------------------------------------------
    task check_after_reset();
        virtual dma_if d = m_g4cfg.dma_vif;
        for (int k = 0; k < m_cfg.num_cores; k++) begin
            int unsigned n = 0;
            while (m_cfg.pix_vif[k].mon_cb.ready !== 1'b1 && n < 100) begin
                @(m_cfg.pix_vif[k].mon_cb);
                n++;
            end
            if (m_cfg.pix_vif[k].mon_cb.ready !== 1'b1)
                `uvm_error(get_name(), $sformatf("Core %0d did not raise s_axis_tready within 100 cycles of reset", k))
        end
        if (d.mon_cb.busy !== 1'b0 || d.mon_cb.tready !== 1'b0)
            `uvm_error(get_name(), $sformatf("Router not idle after reset: busy=%b s_axis_tready=%b", d.mon_cb.busy, d.mon_cb.tready))
        else
            `uvm_info(get_name(), "After reset: every core ready, router idle (busy low, s_axis_tready low)", UVM_LOW)
    endtask

    //--------------------------------------------------------------------------
    // Send one package on the DMA stream. Blocks until the last beat is taken
    // (or the driver times out / a reset cuts it). Returns the driver's
    // timed_out flag.
    //--------------------------------------------------------------------------
    task send_package(image_t imgs [$], string tag = "",
                      int pkg_size = -1, int unsigned gap_pct = 0, int unsigned max_gap = 4,
                      tlast_mode_e tl = TLAST_LAST, int n_beats = -1, int unsigned timeout = 0,
                      output bit timed_out);
        dma_seq seq = dma_seq::type_id::create("dma_seq");
        seq.images     = imgs;
        seq.name_tag   = tag;
        seq.pkg_size   = pkg_size;
        seq.gap_pct    = gap_pct;
        seq.max_gap    = max_gap;
        seq.tlast_mode = tl;
        seq.n_beats    = n_beats;
        seq.timeout    = timeout;
        seq.start(m_g4env.m_dma_agent.m_sqr);
        timed_out = seq.timed_out;
    endtask

    // Same, for the usual case: a whole package, size = number of images
    task send_pkg(image_t imgs [$], string tag = "", int unsigned gap_pct = 0);
        bit to;
        send_package(imgs, tag, -1, gap_pct, 4, TLAST_LAST, -1, 0, to);
    endtask

    // fc_out_ready pattern on one core, in the background
    function ready_seq set_core_ready(int unsigned core, ready_mode_e mode, int unsigned cycles,
                                      int unsigned low_pct = 0);
        ready_seq rdy = ready_seq::type_id::create($sformatf("rdy%0d", core));
        rdy.mode    = mode;
        rdy.cycles  = cycles;
        rdy.low_pct = low_pct;
        fork
            rdy.start(m_env.m_result_agent[core].m_sqr);
        join_none
        return rdy;
    endfunction

    function image_t sample(string nm);
        image_t img;
        if (!m_env.m_known.get_image(nm, img))
            `uvm_fatal(get_name(), $sformatf("Sample %s not loaded (check +G7_DATA / data_dir)", nm))
        return img;
    endfunction

    // Until busy is low and every accepted pixel has reached its core
    task wait_router_idle();
        int unsigned n = 0;
        repeat (3) @(m_cfg.clk_rst_vif.mon_cb);
        while ((m_g4cfg.dma_vif.mon_cb.busy !== 1'b0 || !m_g4env.m_router.idle()) && n < idle_timeout_cycles) begin
            @(m_cfg.clk_rst_vif.mon_cb);
            n++;
        end
        if (n >= idle_timeout_cycles)
            `uvm_error(get_name(), $sformatf("Timeout: router still busy after %0d cycles (busy=%b, %0d pixels queued)",
                                             n, m_g4cfg.dma_vif.mon_cb.busy, m_g4env.m_router.pending_px()))
    endtask

    //--------------------------------------------------------------------------
    // Background watcher, one sample per clock (start with fork/join_none).
    //   busy must rise on the cycle after the router sees tvalid high with
    //   pkg_size_in not 0 while idle (the RTL's IDLE -> STREAMING condition),
    //   and only then. Every fall records how many link bytes the busy period
    //   carried, how many cycles after the last byte busy fell, and how many
    //   images were still computing in the cores.
    //--------------------------------------------------------------------------
    task watch_dma();
        virtual dma_if d = m_g4cfg.dma_vif;
        bit            pb = 0, pv = 0, have_fall = 0;
        int unsigned   ppk = 0, cyc = 0, px = 0, last_hs = 0, fall_cyc = 0;
        w_stop = 0;
        while (!w_stop) begin
            @(d.mon_cb);
            cyc++;
            if (d.mon_cb.rst_n !== 1'b1) begin
                pb = 0; pv = 0; ppk = 0; px = 0; have_fall = 0;
                continue;
            end
            for (int k = 0; k < m_cfg.num_cores; k++)
                if (m_cfg.pix_vif[k].mon_cb.valid === 1'b1 && m_cfg.pix_vif[k].mon_cb.ready === 1'b1) begin
                    px++;
                    last_hs = cyc;
                end
            if (d.mon_cb.busy === 1'b1 && d.mon_cb.tvalid !== 1'b1) w_gap_cyc++;
            if (!pb && d.mon_cb.busy === 1'b1) begin
                w_rise++;
                if (!(pv && ppk != 0))
                    `uvm_error(get_name(), "busy rose although the cycle before had no tvalid with pkg_size_in not 0")
                if (have_fall) w_low.push_back(cyc - fall_cyc);
                have_fall = 0;
            end
            if (!pb && pv && ppk != 0 && d.mon_cb.busy !== 1'b1)
                `uvm_error(get_name(), $sformatf("Router did not leave IDLE: tvalid high with pkg_size_in %0d, busy still low", ppk))
            if (pb && d.mon_cb.busy !== 1'b1) begin
                w_fall++;
                w_period_px.push_back(px);
                w_fall_lag.push_back(cyc - last_hs);
                w_pending.push_back(m_env.m_scoreboard.pending());
                px        = 0;
                fall_cyc  = cyc;
                have_fall = 1;
            end
            pb  = (d.mon_cb.busy === 1'b1);
            pv  = (d.mon_cb.tvalid === 1'b1);
            ppk = d.mon_cb.pkg_size;
        end
    endtask

    // End of test: router empty (unless the test leaves a package open on
    // purpose), then every image has its result (grade 3 drain)
    task drain();
        if (!m_g4env.m_router.expect_open) wait_router_idle();
        wait_for_drain();
    endtask
endclass : g9_g4_base_test
