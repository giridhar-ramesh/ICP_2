// GRADE 4 COPY of tb/env/g9_env_config.svh (21 Dec). The grade 3 file is not changed; this copy
// is compiled only into g9_g4_pkg (diff it against the original to see the changes).
//------------------------------------------------------------------------------
// g9_env_config
//
// One object the test fills in and hands to the environment.
//   grade      3 = one core, no router; 4 = router + 2 cores (added later)
//   num_cores  1 for grade 3; NUM_ACCEL (1 to MAX_CORES) for grade 4
//   data_dir   Group 7's reference vectors (sample images + expected results)
//------------------------------------------------------------------------------
class g9_env_config extends uvm_object;
    `uvm_object_utils(g9_env_config)

    int unsigned grade     = 3;
    int unsigned num_cores = 1;
    string       data_dir  = "dut/data";

    reset_config  m_reset_cfg;
    pix_config    m_pix_cfg    [MAX_CORES];
    result_config m_result_cfg [MAX_CORES];

    // Virtual interfaces from tb_top
    virtual clk_rst_if clk_rst_vif;
    virtual pix_if     pix_vif    [MAX_CORES];
    virtual result_if  result_vif [MAX_CORES];

    function new (string name = "g9_env_config");
        super.new(name);
        m_reset_cfg = reset_config::type_id::create("m_reset_cfg");
        for (int k = 0; k < MAX_CORES; k++) begin
            m_pix_cfg[k]    = pix_config::type_id::create($sformatf("m_pix_cfg%0d", k));
            m_result_cfg[k] = result_config::type_id::create($sformatf("m_result_cfg%0d", k));
            m_pix_cfg[k].core_id    = k;
            m_result_cfg[k].core_id = k;
        end
    endfunction
endclass : g9_env_config
