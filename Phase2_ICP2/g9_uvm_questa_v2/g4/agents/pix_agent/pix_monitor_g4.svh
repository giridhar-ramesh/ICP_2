// GRADE 4 COPY of tb/agents/pix_agent/pix_monitor.svh (21 Dec). The grade 3 file is not changed; this copy
// is compiled only into g9_g4_pkg (diff it against the original to see the changes).
//------------------------------------------------------------------------------
// pix_monitor
//
// Counts pixel handshakes. Every 784 pixels it publishes the image the core
// accepted, tagged with the core number and the time of the last pixel
// (the scoreboard uses that time for the latency check).
// ap_px (grade 4) also publishes every single pixel, for the router model.
// Nothing is connected to it in grade 3.
//------------------------------------------------------------------------------
class pix_monitor extends uvm_monitor;
    `uvm_component_utils(pix_monitor)

    pix_config     m_cfg;
    virtual pix_if vif;
    uvm_analysis_port #(image_item)   ap;
    uvm_analysis_port #(link_px_item) ap_px;

    function new (string name, uvm_component parent);
        super.new(name, parent);
        ap    = new("ap", this);
        ap_px = new("ap_px", this);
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
        link_px_item px;
        forever begin
            @(vif.mon_cb);
            if (vif.mon_cb.rst_n !== 1'b1) begin
                n = 0;
                continue;
            end
            if (vif.mon_cb.valid === 1'b1 && vif.mon_cb.ready === 1'b1) begin
                buf_px[n] = vif.mon_cb.data;
                if (ap_px.size() > 0) begin
                    px = link_px_item::type_id::create("px");
                    px.data    = vif.mon_cb.data;
                    px.core_id = m_cfg.core_id;
                    px.idx     = n;
                    px.t       = $time;
                    ap_px.write(px);
                end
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
