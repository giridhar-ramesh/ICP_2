//------------------------------------------------------------------------------
// result_driver
//
// Drives fc_out_ready only. Each ready_item sets the pattern for a number
// of cycles. When no item is waiting, ready stays high.
//------------------------------------------------------------------------------
class result_driver extends uvm_driver #(ready_item);
    `uvm_component_utils(result_driver)

    result_config     m_cfg;
    virtual result_if vif;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(result_config)::get(this, "", "result_cfg", m_cfg))
            `uvm_fatal(get_name(), "No result_cfg in config db")
        vif = m_cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        vif.ready <= 1'b1;
        @(vif.drv_cb);
        forever begin
            seq_item_port.try_next_item(req);
            if (req == null) begin
                vif.drv_cb.ready <= 1'b1;
                @(vif.drv_cb);
            end else begin
                repeat (req.cycles) begin
                    case (req.mode)
                        READY_ALWAYS: vif.drv_cb.ready <= 1'b1;
                        READY_LOW   : vif.drv_cb.ready <= 1'b0;
                        READY_RANDOM: vif.drv_cb.ready <= ($urandom_range(99) >= req.low_pct);
                    endcase
                    @(vif.drv_cb);
                end
                seq_item_port.item_done();
            end
        end
    endtask
endclass : result_driver
