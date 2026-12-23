// GRADE 4 COPY of tb/env/g9_env.svh (21 Dec). The grade 3 file is not changed; this copy
// is compiled only into g9_g4_pkg (diff it against the original to see the changes).
//------------------------------------------------------------------------------
// g9_env
//
// Grade 3: reset agent, pix agent (active), result agent (active),
// reference model and scoreboard. Step 4 adds the virtual sequencer,
// step 5 the coverage collector, grade 4 the axis_in agent and core 1.
//------------------------------------------------------------------------------
class g9_env extends uvm_env;
    `uvm_component_utils(g9_env)

    g9_env_config         m_cfg;
    reset_agent           m_reset_agent;
    pix_agent             m_pix_agent    [MAX_CORES];
    result_agent          m_result_agent [MAX_CORES];
    g9_scoreboard         m_scoreboard;
    g9_known_answer_model m_known;
    g9_python_model       m_python;
    g9_coverage           m_cov;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        string dir;
        super.build_phase(phase);
        if (!uvm_config_db #(g9_env_config)::get(this, "", "env_cfg", m_cfg))
            `uvm_fatal(get_name(), "No env_cfg in config db")

        m_cfg.m_reset_cfg.vif = m_cfg.clk_rst_vif;
        uvm_config_db #(reset_config)::set(this, "m_reset_agent", "reset_cfg", m_cfg.m_reset_cfg);
        m_reset_agent = reset_agent::type_id::create("m_reset_agent", this);

        for (int k = 0; k < m_cfg.num_cores; k++) begin
            string pn = $sformatf("m_pix_agent%0d", k);
            string rn = $sformatf("m_result_agent%0d", k);
            m_cfg.m_pix_cfg[k].vif       = m_cfg.pix_vif[k];
            m_cfg.m_pix_cfg[k].is_active = (m_cfg.grade == 3) ? UVM_ACTIVE : UVM_PASSIVE;
            uvm_config_db #(pix_config)::set(this, pn, "pix_cfg", m_cfg.m_pix_cfg[k]);
            m_pix_agent[k] = pix_agent::type_id::create(pn, this);
            m_cfg.m_result_cfg[k].vif = m_cfg.result_vif[k];
            uvm_config_db #(result_config)::set(this, rn, "result_cfg", m_cfg.m_result_cfg[k]);
            m_result_agent[k] = result_agent::type_id::create(rn, this);
        end

        // Group 7's known sample answers: used by the tests to fetch the
        // MNIST images, and to self-check the Python model below
        if (!$value$plusargs("G7_DATA=%s", dir)) dir = m_cfg.data_dir;
        m_known = g9_known_answer_model::type_id::create("m_known");
        void'(m_known.load_sample(dir, 6));
        void'(m_known.load_sample(dir, 0));
        void'(m_known.load_sample(dir, 1));

        m_scoreboard = g9_scoreboard::type_id::create("m_scoreboard", this);
        m_scoreboard.m_ref = choose_ref_model();

        // Functional coverage collector (V-plan v2 section 4)
        m_cov = g9_coverage::type_id::create("m_cov", this);
        m_cov.m_cfg   = m_cfg;
        m_cov.m_known = m_known;
    endfunction

    // Reference model for the scoreboard.
    //   default     : Group 7's Python fixed-point model (step 3)
    //   +REF=known  : only the three known answers (step 2 behaviour)
    // The Python model is checked against the sample 6 golden result first;
    // if Python can't be run, the TB falls back to the known answers.
    function g9_ref_model choose_ref_model();
        string   mode;
        image_t  img;
        scores_t s_py, s_gold;
        if ($value$plusargs("REF=%s", mode) && mode == "known") begin
            `uvm_info(get_name(), "Reference model: known answers only (+REF=known)", UVM_LOW)
            return m_known;
        end
        m_python = g9_python_model::type_id::create("m_python");
        if (!m_known.get_image("mnist6", img) || !m_known.predict(img, s_gold)) begin
            `uvm_warning(get_name(), "Sample 6 not loaded, cannot self-check the Python model")
            return m_python;
        end
        if (!m_python.predict(img, s_py)) begin
            `uvm_warning(get_name(), {"Python model could not be run. Falling back to the known answers: ",
                                      "only MNIST samples 0, 1, 6 will be checked. Check that 'python' works ",
                                      "in a command window, or pass +PYTHON=<full path to python.exe>."})
            return m_known;
        end
        if (s_py != s_gold)
            `uvm_error(get_name(), $sformatf("Python model self-check FAILED on sample 6\n  python: %s\n  golden: %s",
                                             scores2string(s_py), scores2string(s_gold)))
        else
            `uvm_info(get_name(), $sformatf("Reference model: Group 7 Python model (self-check on sample 6 OK: %s)",
                                            scores2string(s_py)), UVM_LOW)
        return m_python;
    endfunction

    function void connect_phase(uvm_phase phase);
        m_reset_agent.m_mon.ap.connect(m_scoreboard.rst_imp);
        m_pix_agent[0].m_mon.ap.connect(m_scoreboard.pix0_imp);
        m_result_agent[0].m_mon.ap.connect(m_scoreboard.res0_imp);
        m_pix_agent[0].m_mon.ap.connect(m_cov.img_imp);
        m_result_agent[0].m_mon.ap.connect(m_cov.res_imp);
        if (m_cfg.num_cores > 1) begin
            m_pix_agent[1].m_mon.ap.connect(m_scoreboard.pix1_imp);
            m_result_agent[1].m_mon.ap.connect(m_scoreboard.res1_imp);
        end
        if (m_cfg.num_cores > 2) begin
            m_pix_agent[2].m_mon.ap.connect(m_scoreboard.pix2_imp);
            m_result_agent[2].m_mon.ap.connect(m_scoreboard.res2_imp);
        end
    endfunction
endclass : g9_env
