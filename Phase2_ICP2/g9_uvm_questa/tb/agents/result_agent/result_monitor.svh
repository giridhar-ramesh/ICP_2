//------------------------------------------------------------------------------
// result_monitor
//
// Captures each fc_out handshake, unpacks the ten scores and records when
// fc_out_valid first went high for this result (for the latency check).
//------------------------------------------------------------------------------
class result_monitor extends uvm_monitor;
    `uvm_component_utils(result_monitor)

    result_config     m_cfg;
    virtual result_if vif;
    uvm_analysis_port #(result_item) ap;

    function new (string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(result_config)::get(this, "", "result_cfg", m_cfg))
            `uvm_fatal(get_name(), "No result_cfg in config db")
        vif = m_cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        bit         waiting = 0;
        time        t_valid;
        result_item item;
        forever begin
            @(vif.mon_cb);
            if (vif.mon_cb.rst_n !== 1'b1) begin
                waiting = 0;
                continue;
            end
            if (vif.mon_cb.valid === 1'b1 && !waiting) begin
                waiting = 1;
                t_valid = $time;
            end
            if (vif.mon_cb.valid === 1'b1 && vif.mon_cb.ready === 1'b1) begin
                item = result_item::type_id::create("result");
                item.core_id        = m_cfg.core_id;
                item.raw            = vif.mon_cb.data;
                item.valid_time     = t_valid;
                item.handshake_time = $time;
                item.unpack();
                `uvm_info(get_name(), {"Result: ", item.convert2string()}, UVM_HIGH)
                ap.write(item);
                waiting = 0;
            end
        end
    endtask
endclass : result_monitor
