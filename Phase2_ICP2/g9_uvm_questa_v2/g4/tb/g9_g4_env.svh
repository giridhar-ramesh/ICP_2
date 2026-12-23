//------------------------------------------------------------------------------
// g9_g4_env_config / g9_g4_env (grade 4)
//
// The grade 3 env already builds one passive pix agent per router-to-core link
// (grade = 4), one result agent per core, the score check and the coverage
// collector. The grade 4 env adds on top:
//   - the DMA agent (drives the 32-bit stream and pkg_size_in)
//   - the router model, fed by the DMA monitor, the reset monitor and every
//     link monitor's per-pixel port
//   - g9_g4_coverage, the grade 4 covergroups (reads the interfaces directly)
//------------------------------------------------------------------------------
class g9_g4_env_config extends g9_env_config;
    `uvm_object_utils(g9_g4_env_config)

    dma_config     m_dma_cfg;
    virtual dma_if dma_vif;

    function new (string name = "g9_g4_env_config");
        super.new(name);
        grade     = 4;
        num_cores = 2;
        m_dma_cfg = dma_config::type_id::create("m_dma_cfg");
    endfunction
endclass : g9_g4_env_config


class g9_g4_env extends g9_env;
    `uvm_component_utils(g9_g4_env)

    g9_g4_env_config m_g4cfg;
    dma_agent        m_dma_agent;
    g9_router_model  m_router;
    g9_g4_coverage   m_g4cov;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!$cast(m_g4cfg, m_cfg))
            `uvm_fatal(get_name(), "env_cfg is not a g9_g4_env_config")
        if (m_cfg.num_cores < 1 || m_cfg.num_cores > MAX_CORES)
            `uvm_fatal(get_name(), $sformatf("num_cores = %0d, the bench supports 1 to %0d", m_cfg.num_cores, MAX_CORES))

        m_g4cfg.m_dma_cfg.vif = m_g4cfg.dma_vif;
        uvm_config_db #(dma_config)::set(this, "m_dma_agent", "dma_cfg", m_g4cfg.m_dma_cfg);
        m_dma_agent = dma_agent::type_id::create("m_dma_agent", this);

        m_router = g9_router_model::type_id::create("m_router", this);
        m_router.num_cores = m_cfg.num_cores;

        uvm_config_db #(int unsigned)::set(this, "m_g4cov", "num_cores", m_cfg.num_cores);
        m_g4cov = g9_g4_coverage::type_id::create("m_g4cov", this);
        m_g4cov.dma_vif   = m_g4cfg.dma_vif;
        for (int k = 0; k < m_cfg.num_cores; k++) begin
            m_g4cov.pix_vif[k]    = m_cfg.pix_vif[k];
            m_g4cov.result_vif[k] = m_cfg.result_vif[k];
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        m_dma_agent.m_mon.ap.connect(m_router.dma_imp);
        m_reset_agent.m_mon.ap.connect(m_router.rst_imp);
        for (int k = 0; k < m_cfg.num_cores; k++)
            m_pix_agent[k].m_mon.ap_px.connect(m_router.m_link[k].analysis_export);
    endfunction
endclass : g9_g4_env
