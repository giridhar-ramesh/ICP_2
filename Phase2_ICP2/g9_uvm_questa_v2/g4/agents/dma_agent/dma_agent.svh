//------------------------------------------------------------------------------
// dma_agent (grade 4): sequencer + driver when active, monitor always.
//------------------------------------------------------------------------------
class dma_agent extends uvm_agent;
    `uvm_component_utils(dma_agent)

    dma_config                m_cfg;
    uvm_sequencer #(dma_item) m_sqr;
    dma_driver                m_drv;
    dma_monitor               m_mon;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(dma_config)::get(this, "", "dma_cfg", m_cfg))
            `uvm_fatal(get_name(), "No dma_cfg in config db")
        uvm_config_db #(dma_config)::set(this, "*", "dma_cfg", m_cfg);
        m_mon = dma_monitor::type_id::create("m_mon", this);
        if (m_cfg.is_active == UVM_ACTIVE) begin
            m_sqr = uvm_sequencer #(dma_item)::type_id::create("m_sqr", this);
            m_drv = dma_driver::type_id::create("m_drv", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (m_cfg.is_active == UVM_ACTIVE)
            m_drv.seq_item_port.connect(m_sqr.seq_item_export);
    endfunction
endclass : dma_agent
