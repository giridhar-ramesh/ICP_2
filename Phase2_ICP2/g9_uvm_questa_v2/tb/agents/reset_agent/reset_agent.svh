//------------------------------------------------------------------------------
// reset_agent: sequencer + driver when active, monitor always.
//------------------------------------------------------------------------------
class reset_agent extends uvm_agent;
    `uvm_component_utils(reset_agent)

    reset_config                  m_cfg;
    uvm_sequencer #(reset_item)   m_sqr;
    reset_driver                  m_drv;
    reset_monitor                 m_mon;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(reset_config)::get(this, "", "reset_cfg", m_cfg))
            `uvm_fatal(get_name(), "No reset_cfg in config db")
        uvm_config_db #(reset_config)::set(this, "*", "reset_cfg", m_cfg);
        m_mon = reset_monitor::type_id::create("m_mon", this);
        if (m_cfg.is_active == UVM_ACTIVE) begin
            m_sqr = uvm_sequencer #(reset_item)::type_id::create("m_sqr", this);
            m_drv = reset_driver::type_id::create("m_drv", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (m_cfg.is_active == UVM_ACTIVE)
            m_drv.seq_item_port.connect(m_sqr.seq_item_export);
    endfunction
endclass : reset_agent
