//------------------------------------------------------------------------------
// g9_env_config
//
// One object the test fills in and hands to the environment.
//   grade      3 = one core, no router (3 agents); 4 = router + 2 cores (6 agents)
//   num_cores  1 for grade 3, 2 for grade 4
// Step 1 only has the reset agent; pix/result configs are added in step 2.
//------------------------------------------------------------------------------
class g9_env_config extends uvm_object;
    `uvm_object_utils(g9_env_config)

    int unsigned grade     = 3;
    int unsigned num_cores = 1;

    reset_config m_reset_cfg;

    // Virtual interfaces from tb_top
    virtual clk_rst_if clk_rst_vif;
    virtual pix_if     pix_vif    [2];
    virtual result_if  result_vif [2];

    function new (string name = "g9_env_config");
        super.new(name);
        m_reset_cfg = reset_config::type_id::create("m_reset_cfg");
    endfunction
endclass : g9_env_config
