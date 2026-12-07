//------------------------------------------------------------------------------
// pix_driver
//
// Sends one pixel per handshake into the core:
//   - optional idle gap (valid low) before a pixel
//   - holds data/valid until ready (ready/valid rule)
//   - images follow each other with no gap unless a gap is asked for
// A reset in the middle of an image drops the rest of it.
//------------------------------------------------------------------------------
class pix_driver extends uvm_driver #(image_item);
    `uvm_component_utils(pix_driver)

    pix_config     m_cfg;
    virtual pix_if vif;
    time           last_edge = -1;   // time of the most recent clock edge

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(pix_config)::get(this, "", "pix_cfg", m_cfg))
            `uvm_fatal(get_name(), "No pix_cfg in config db")
        vif = m_cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        vif.valid <= 1'b0;
        vif.data  <= 8'h00;
        // Keep track of clock edges, so a new image always starts on one
        fork
            forever begin
                @(vif.drv_cb);
                last_edge = $time;
            end
        join_none
        forever begin
            seq_item_port.get_next_item(req);
            drive_image(req);
            seq_item_port.item_done();
        end
    endtask

    task drive_image(image_item item);
        // Line up with a clock edge (images that follow straight on already are)
        if ($time != last_edge) @(vif.drv_cb);
        // Wait for reset to be released
        while (vif.drv_cb.rst_n !== 1'b1) @(vif.drv_cb);
        for (int p = 0; p < IMG_PIXELS; p++) begin
            if (item.gap_pct > 0 && $urandom_range(99) < item.gap_pct) begin
                vif.drv_cb.valid <= 1'b0;
                repeat ($urandom_range(item.max_gap, 1)) @(vif.drv_cb);
            end
            vif.drv_cb.data  <= item.pixels[p];
            vif.drv_cb.valid <= 1'b1;
            do @(vif.drv_cb);
            while (vif.drv_cb.ready !== 1'b1 && vif.drv_cb.rst_n === 1'b1);
            if (vif.drv_cb.rst_n !== 1'b1) begin
                `uvm_info(get_name(), $sformatf("Reset during image: dropped at pixel %0d", p), UVM_MEDIUM)
                break;
            end
        end
        vif.drv_cb.valid <= 1'b0;
    endtask
endclass : pix_driver
