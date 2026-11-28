//------------------------------------------------------------------------------
// pix_monitor
//
// Counts pixel handshakes. Every 784 pixels it publishes the image the core
// accepted, tagged with the core number and the time of the last pixel
// (the scoreboard uses that time for the latency check).
//------------------------------------------------------------------------------
class pix_monitor extends uvm_monitor;
    `uvm_component_utils(pix_monitor)

    pix_config     m_cfg;
    virtual pix_if vif;
    uvm_analysis_port #(image_item) ap;

    function new (string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(pix_config)::get(this, "", "pix_cfg", m_cfg))
            `uvm_fatal(get_name(), "No pix_cfg in config db")
        vif = m_cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        image_t      buf_px;
        int unsigned n = 0;
        image_item   item;
        forever begin
            @(vif.mon_cb);
            if (vif.mon_cb.rst_n !== 1'b1) begin
                n = 0;
                continue;
            end
            if (vif.mon_cb.valid === 1'b1 && vif.mon_cb.ready === 1'b1) begin
                buf_px[n] = vif.mon_cb.data;
                n++;
                if (n == IMG_PIXELS) begin
                    item = image_item::type_id::create("seen_img");
                    item.pixels          = buf_px;
                    item.core_id         = m_cfg.core_id;
                    item.last_pixel_time = $time;
                    `uvm_info(get_name(), {"Core accepted image: ", item.convert2string()}, UVM_HIGH)
                    ap.write(item);
                    n = 0;
                end
            end
        end
    endtask
endclass : pix_monitor
