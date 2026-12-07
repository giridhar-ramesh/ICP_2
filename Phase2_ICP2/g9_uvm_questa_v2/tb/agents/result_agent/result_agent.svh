//------------------------------------------------------------------------------
// result_agent: sequencer + driver (fc_out_ready) when active, monitor always.
//------------------------------------------------------------------------------
class result_agent extends uvm_agent;
    `uvm_component_utils(result_agent)

    result_config               m_cfg;
    uvm_sequencer #(ready_item) m_sqr;
    result_driver               m_drv;
    result_monitor              m_mon;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(result_config)::get(this, "", "result_cfg", m_cfg))
            `uvm_fatal(get_name(), "No result_cfg in config db")
        uvm_config_db #(result_config)::set(this, "*", "result_cfg", m_cfg);
        m_mon = result_monitor::type_id::create("m_mon", this);
        if (m_cfg.is_active == UVM_ACTIVE) begin
            m_sqr = uvm_sequencer #(ready_item)::type_id::create("m_sqr", this);
            m_drv = result_driver::type_id::create("m_drv", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (m_cfg.is_active == UVM_ACTIVE)
            m_drv.seq_item_port.connect(m_sqr.seq_item_export);
    endfunction
endclass : result_agent
