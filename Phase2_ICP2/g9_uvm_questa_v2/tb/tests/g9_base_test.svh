//------------------------------------------------------------------------------
// g9_base_test
//
// Every test extends this one. It
//   - fetches the virtual interfaces that tb_top put in the config db
//   - fills in g9_env_config and builds g9_env
//   - resets the DUT and checks it raises s_axis_tready
//   - calls run_traffic()   <- what each test overrides
//   - waits until every image has given its result (or times out)
//------------------------------------------------------------------------------
class g9_base_test extends uvm_test;
    `uvm_component_utils(g9_base_test)

    g9_env_config m_cfg;
    g9_env        m_env;
    int unsigned  drain_timeout_cycles = 50000;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        m_cfg = g9_env_config::type_id::create("m_cfg");
        if (!uvm_config_db #(virtual clk_rst_if)::get(this, "", "clk_rst_vif", m_cfg.clk_rst_vif))
            `uvm_fatal(get_name(), "No clk_rst_vif from tb_top")
        if (!uvm_config_db #(virtual pix_if)::get(this, "", "pix_vif0", m_cfg.pix_vif[0]))
            `uvm_fatal(get_name(), "No pix_vif0 from tb_top")
        if (!uvm_config_db #(virtual result_if)::get(this, "", "result_vif0", m_cfg.result_vif[0]))
            `uvm_fatal(get_name(), "No result_vif0 from tb_top")
        uvm_config_db #(g9_env_config)::set(this, "m_env", "env_cfg", m_cfg);
        m_env = g9_env::type_id::create("m_env", this);
    endfunction

    function void end_of_elaboration_phase(uvm_phase phase);
        uvm_top.print_topology();
    endfunction

    task run_phase(uvm_phase phase);
        phase.raise_objection(this);
        do_reset(0, 10);
        check_ready_after_reset();
        run_traffic();
        wait_for_drain();
        repeat (20) @(m_cfg.clk_rst_vif.mon_cb);
        phase.drop_objection(this);
    endtask

    // Override in each test
    virtual task run_traffic();
    endtask

    //--------------------------------------------------------------------------
    // Helpers for the tests
    //--------------------------------------------------------------------------

    // Reset after 'delay' cycles for 'length' cycles
    task do_reset(int unsigned delay = 0, int unsigned length = 10);
        reset_seq rst = reset_seq::type_id::create("rst");
        if (!rst.randomize() with { delay == local::delay; length == local::length; })
            `uvm_fatal(get_name(), "Failed to randomize reset_seq")
        rst.start(m_env.m_reset_agent.m_sqr);
    endtask

    task check_ready_after_reset();
        int unsigned n = 0;
        while (m_cfg.pix_vif[0].mon_cb.ready !== 1'b1 && n < 100) begin
            @(m_cfg.pix_vif[0].mon_cb);
            n++;
        end
        if (m_cfg.pix_vif[0].mon_cb.ready === 1'b1)
            `uvm_info(get_name(), $sformatf("DUT raised s_axis_tready %0d cycles after reset", n), UVM_LOW)
        else
            `uvm_error(get_name(), "DUT did not raise s_axis_tready within 100 cycles of reset")
    endtask

    // Send one of Group 7's sample images ("mnist6", "mnist0", "mnist1")
    task send_sample(string nm, int unsigned gap_pct = 0);
        image_seq seq = image_seq::type_id::create("img_seq");
        if (!m_env.m_known.get_image(nm, seq.pixels))
            `uvm_fatal(get_name(), $sformatf("Sample %s not loaded (check +G7_DATA / data_dir)", nm))
        seq.use_pixels = 1;
        seq.name_tag   = nm;
        seq.gap_pct    = gap_pct;
        seq.start(m_env.m_pix_agent[0].m_sqr);
    endtask

    // Send one generated image of the given type (zero, full, impulse, ...)
    task send_type(img_type_e t, int unsigned gap_pct = 0);
        image_seq seq = image_seq::type_id::create("img_seq");
        seq.fix_type = 1;
        seq.img_type = t;
        seq.gap_pct  = gap_pct;
        seq.start(m_env.m_pix_agent[0].m_sqr);
    endtask

    // Make (but don't send) one generated image of the given type
    function image_t make_image(img_type_e t);
        image_item it = image_item::type_id::create("tmp");
        if (!it.randomize() with { img_type == t; }) `uvm_fatal(get_name(), "Failed to make image")
        return it.pixels;
    endfunction

    // Send a fixed set of pixels
    task send_pixels(image_t px, string tag, int unsigned gap_pct = 0);
        image_seq seq = image_seq::type_id::create("img_seq");
        seq.use_pixels = 1;
        seq.pixels     = px;
        seq.name_tag   = tag;
        seq.gap_pct    = gap_pct;
        seq.start(m_env.m_pix_agent[0].m_sqr);
    endtask

    // Send one generated image of a random type
    task send_random(int unsigned gap_pct = 0);
        image_seq seq = image_seq::type_id::create("img_seq");
        seq.gap_pct = gap_pct;
        seq.start(m_env.m_pix_agent[0].m_sqr);
    endtask

    // Start a fc_out_ready pattern in the background and return straight away.
    // When it ends, the result driver goes back to ready high.
    function ready_seq start_ready(ready_mode_e mode, int unsigned cycles, int unsigned low_pct = 0);
        ready_seq rdy = ready_seq::type_id::create("rdy");
        rdy.mode    = mode;
        rdy.cycles  = cycles;
        rdy.low_pct = low_pct;
        fork
            rdy.start(m_env.m_result_agent[0].m_sqr);
        join_none
        return rdy;
    endfunction

    // Wait until the core offers a result (fc_out_valid high), or time out.
    // Returns 1 if it came.
    task wait_result_valid(output bit seen, input int unsigned timeout = 5000);
        int unsigned n = 0;
        seen = 0;
        while (n < timeout) begin
            @(m_cfg.result_vif[0].mon_cb);
            if (m_cfg.result_vif[0].mon_cb.valid === 1'b1) begin
                seen = 1;
                return;
            end
            n++;
        end
    endtask

    // Wait n clock cycles
    task cycles(int unsigned n);
        repeat (n) @(m_cfg.clk_rst_vif.mon_cb);
    endtask

    // Wait until the scoreboard has no image left without a result
    task wait_for_drain();
        int unsigned n = 0;
        // give the last image time to be accepted by the monitor
        repeat (5) @(m_cfg.clk_rst_vif.mon_cb);
        while (m_env.m_scoreboard.pending() > 0 && n < drain_timeout_cycles) begin
            @(m_cfg.clk_rst_vif.mon_cb);
            n++;
        end
        if (m_env.m_scoreboard.pending() > 0)
            `uvm_error(get_name(), $sformatf("Timeout: %0d images still without a result after %0d cycles",
                                             m_env.m_scoreboard.pending(), n))
    endtask
endclass : g9_base_test
