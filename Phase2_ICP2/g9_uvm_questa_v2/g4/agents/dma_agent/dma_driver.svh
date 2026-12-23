//------------------------------------------------------------------------------
// dma_driver (grade 4)
//
// Sends one package per item on the 32-bit DMA stream:
//   - pkg_size_in is set together with the first beat and held for the whole
//     package (F-IR-20). It is not changed after the last beat, so a package
//     that follows straight on presents its own size with its own first beat:
//     the router takes that beat while it sends the last byte of the previous
//     package and latches pkg_size one cycle later (measured 19 Dec)
//   - optional idle cycles (tvalid low) before a beat
//   - tvalid/tdata/tlast held until tready (AXI-Stream rule)
//   - never more beats than the package needs (F-IR-22)
//   - a reset drops the rest of the package; a timeout (item.timeout cycles
//     without a handshake) drops it too and is reported in item.timed_out
//------------------------------------------------------------------------------
class dma_driver extends uvm_driver #(dma_item);
    `uvm_component_utils(dma_driver)

    dma_config     m_cfg;
    virtual dma_if vif;
    time           last_edge = -1;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(dma_config)::get(this, "", "dma_cfg", m_cfg))
            `uvm_fatal(get_name(), "No dma_cfg in config db")
        vif = m_cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        vif.tvalid   <= 1'b0;
        vif.tdata    <= '0;
        vif.tlast    <= 1'b0;
        vif.pkg_size <= '0;
        fork
            forever begin
                @(vif.drv_cb);
                last_edge = $time;
            end
        join_none
        forever begin
            seq_item_port.get_next_item(req);
            drive_package(req);
            seq_item_port.item_done();
        end
    endtask

    task drive_package(dma_item item);
        int unsigned nb = item.total_beats();
        int          tlast_beat;
        int unsigned waited;

        case (item.tlast_mode)
            TLAST_LAST  : tlast_beat = nb - 1;
            TLAST_EARLY : tlast_beat = (nb >= 2) ? nb - 2 : -1;
            TLAST_RANDOM: tlast_beat = (nb >= 1) ? $urandom_range(nb - 1) : -1;
            default     : tlast_beat = -1;
        endcase
        item.timed_out  = 0;
        item.beats_sent = 0;

        if ($time != last_edge) @(vif.drv_cb);
        while (vif.drv_cb.rst_n !== 1'b1) @(vif.drv_cb);

        for (int unsigned b = 0; b < nb; b++) begin
            if (item.gap_pct > 0 && $urandom_range(99) < item.gap_pct) begin
                bit rst_in_gap = 0;
                vif.drv_cb.tvalid <= 1'b0;
                vif.drv_cb.tlast  <= 1'b0;
                // a reset during the gap also ends the package (a 1-cycle reset
                // must not be missed here)
                repeat ($urandom_range(item.max_gap, 1)) begin
                    @(vif.drv_cb);
                    if (vif.drv_cb.rst_n !== 1'b1) rst_in_gap = 1;
                end
                if (rst_in_gap) begin
                    `uvm_info(get_name(), $sformatf("Reset during a gap: package dropped at beat %0d of %0d", b, nb), UVM_MEDIUM)
                    break;
                end
            end
            vif.drv_cb.tdata    <= item.beat(b);
            vif.drv_cb.tlast    <= (b == tlast_beat);
            vif.drv_cb.pkg_size <= item.pkg_size[10:0];
            vif.drv_cb.tvalid   <= 1'b1;
            waited = 0;
            do begin
                @(vif.drv_cb);
                waited++;
            end while (vif.drv_cb.tready !== 1'b1 && vif.drv_cb.rst_n === 1'b1 &&
                       (item.timeout == 0 || waited < item.timeout));
            if (vif.drv_cb.rst_n !== 1'b1) begin
                `uvm_info(get_name(), $sformatf("Reset during package: dropped at beat %0d of %0d", b, nb), UVM_MEDIUM)
                break;
            end
            if (vif.drv_cb.tready !== 1'b1) begin
                item.timed_out = 1;
                `uvm_info(get_name(), $sformatf("No tready for %0d cycles at beat %0d of %0d: package dropped (expected in this test)",
                                                waited, b, nb), UVM_LOW)
                break;
            end
            item.beats_sent++;
        end
        vif.drv_cb.tvalid <= 1'b0;
        vif.drv_cb.tlast  <= 1'b0;
    endtask
endclass : dma_driver
