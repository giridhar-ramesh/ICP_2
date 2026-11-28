//------------------------------------------------------------------------------
// reset_monitor
//
// Publishes a reset_item every time rst_n changes, so the scoreboard can
// empty its queues when reset goes low.
//------------------------------------------------------------------------------
class reset_monitor extends uvm_monitor;
    `uvm_component_utils(reset_monitor)

    reset_config       m_cfg;
    virtual clk_rst_if vif;
    uvm_analysis_port #(reset_item) ap;

    function new (string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(reset_config)::get(this, "", "reset_cfg", m_cfg))
            `uvm_fatal(get_name(), "No reset_cfg in config db")
        vif = m_cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        logic last = 1'bx;
        reset_item item;
        forever begin
            @(vif.mon_cb);
            if (vif.mon_cb.rst_n !== last) begin
                last = vif.mon_cb.rst_n;
                item = reset_item::type_id::create("rst_seen");
                item.asserted = (last === 1'b0);
                `uvm_info(get_name(), item.asserted ? "Reset asserted" : "Reset released", UVM_MEDIUM)
                ap.write(item);
            end
        end
    endtask
endclass : reset_monitor
