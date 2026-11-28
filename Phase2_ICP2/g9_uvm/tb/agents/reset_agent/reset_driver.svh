//------------------------------------------------------------------------------
// reset_driver
//
// rst_n starts low at time 0 (so the DUT never runs out of reset by accident),
// then each reset_item: wait 'delay' cycles, pull rst_n low for 'length'
// cycles, release it.
//------------------------------------------------------------------------------
class reset_driver extends uvm_driver #(reset_item);
    `uvm_component_utils(reset_driver)

    reset_config       m_cfg;
    virtual clk_rst_if vif;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(reset_config)::get(this, "", "reset_cfg", m_cfg))
            `uvm_fatal(get_name(), "No reset_cfg in config db")
        vif = m_cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        vif.rst_n <= 1'b0;
        forever begin
            seq_item_port.get_next_item(req);
            repeat (req.delay) @(vif.drv_cb);
            vif.drv_cb.rst_n <= 1'b0;
            repeat (req.length) @(vif.drv_cb);
            vif.drv_cb.rst_n <= 1'b1;
            @(vif.drv_cb);
            seq_item_port.item_done();
        end
    endtask
endclass : reset_driver
