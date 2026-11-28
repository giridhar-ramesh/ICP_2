//------------------------------------------------------------------------------
// g9_env
//
// Step 1: only the reset agent. Step 2 adds the pix agent and result agent,
// step 3 the scoreboard, step 4 the virtual sequencer, step 5 the coverage
// collector.
//------------------------------------------------------------------------------
class g9_env extends uvm_env;
    `uvm_component_utils(g9_env)

    g9_env_config m_cfg;
    reset_agent   m_reset_agent;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(g9_env_config)::get(this, "", "env_cfg", m_cfg))
            `uvm_fatal(get_name(), "No env_cfg in config db")

        m_cfg.m_reset_cfg.vif = m_cfg.clk_rst_vif;
        uvm_config_db #(reset_config)::set(this, "m_reset_agent", "reset_cfg", m_cfg.m_reset_cfg);
        m_reset_agent = reset_agent::type_id::create("m_reset_agent", this);
    endfunction
endclass : g9_env
