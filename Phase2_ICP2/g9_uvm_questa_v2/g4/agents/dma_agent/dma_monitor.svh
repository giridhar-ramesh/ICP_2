//------------------------------------------------------------------------------
// dma_monitor (grade 4)
//
// Watches the DMA side of the router and reports, in this order per cycle:
//   PKG_START  on the cycle the router leaves IDLE: busy low, tvalid high and
//              pkg_size_in not 0 (the RTL's own condition). pkg_size_in is
//              sampled on that cycle, which is when the RTL latches it. It is
//              not the cycle of the first beat: after an idle gap it is one
//              cycle before it, for back-to-back packages one cycle after it
//   BEAT       every accepted beat (tvalid && tready), with tlast and the
//              number of idle cycles before it
//------------------------------------------------------------------------------
class dma_monitor extends uvm_monitor;
    `uvm_component_utils(dma_monitor)

    dma_config     m_cfg;
    virtual dma_if vif;
    uvm_analysis_port #(dma_beat_item) ap;

    function new (string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(dma_config)::get(this, "", "dma_cfg", m_cfg))
            `uvm_fatal(get_name(), "No dma_cfg in config db")
        vif = m_cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        dma_beat_item it;
        int unsigned  gap = 0;
        forever begin
            @(vif.mon_cb);
            if (vif.mon_cb.rst_n !== 1'b1) begin
                gap = 0;
                continue;
            end
            if (vif.mon_cb.busy === 1'b0 && vif.mon_cb.tvalid === 1'b1 && vif.mon_cb.pkg_size != 0) begin
                it = dma_beat_item::type_id::create("pkg_start");
                it.kind     = DMA_PKG_START;
                it.pkg_size = vif.mon_cb.pkg_size;
                it.t        = $time;
                `uvm_info(get_name(), it.convert2string(), UVM_HIGH)
                ap.write(it);
            end
            if (vif.mon_cb.tvalid === 1'b1 && vif.mon_cb.tready === 1'b1) begin
                it = dma_beat_item::type_id::create("beat");
                it.kind = DMA_BEAT;
                it.data = vif.mon_cb.tdata;
                it.last = vif.mon_cb.tlast;
                it.gap  = gap;
                it.t    = $time;
                ap.write(it);
                gap = 0;
            end else if (vif.mon_cb.tvalid !== 1'b1) begin
                gap++;
            end
        end
    endtask
endclass : dma_monitor
