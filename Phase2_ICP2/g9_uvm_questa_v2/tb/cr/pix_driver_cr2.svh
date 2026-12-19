//------------------------------------------------------------------------------
// pix_driver_cr2  (constrained-random round 2, 19 Dec)
//
// pix_driver_cr with the K4 input gaps. The test sets gap_style, gap_where
// and gap_chance before each image; the driver ignores the item's own
// gap_pct. Before a pixel that is allowed a gap (by gap_where), it drops
// tvalid for a random length (by gap_style) with chance gap_chance %.
// Reset handling is the same as pix_driver_cr.
// (drive_image_cr is not virtual, so run_phase is repeated here.)
//------------------------------------------------------------------------------
class pix_driver_cr2 extends pix_driver_cr;
    `uvm_component_utils(pix_driver_cr2)

    g9_gap_style_e gap_style  = GAP_NONE;
    g9_gap_where_e gap_where  = GW_ANY;
    int unsigned   gap_chance = 0;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function bit gap_allowed(int p);
        case (gap_where)
            GW_ROW_EDGE  : return (p % 28 == 0) || (p % 28 == 27);
            GW_LAST28    : return (p >= 756);
            GW_BEFORE_783: return (p == 783);
            default      : return (p > 0);
        endcase
    endfunction

    function int unsigned gap_len();
        case (gap_style)
            GAP_SHORT: return $urandom_range(3, 1);
            GAP_LONG : return $urandom_range(20, 4);
            GAP_VLONG: return $urandom_range(500, 21);
            default  : return 0;
        endcase
    endfunction

    task run_phase(uvm_phase phase);
        vif.valid <= 1'b0;
        vif.data  <= 8'h00;
        fork
            forever begin
                @(vif.drv_cb);
                last_edge = $time;
                if (vif.drv_cb.rst_n !== 1'b1) rst_seen = 1;
            end
        join_none
        forever begin
            seq_item_port.get_next_item(req);
            drive_image_cr2(req);
            seq_item_port.item_done();
        end
    endtask

    task drive_image_cr2(image_item item);
        if ($time != last_edge) @(vif.drv_cb);
        while (vif.drv_cb.rst_n !== 1'b1) @(vif.drv_cb);
        rst_seen = 0;
        for (int p = 0; p < IMG_PIXELS; p++) begin
            if (gap_style != GAP_NONE && gap_allowed(p) && $urandom_range(99) < gap_chance) begin
                vif.drv_cb.valid <= 1'b0;
                repeat (gap_len()) @(vif.drv_cb);
                if (in_reset()) begin
                    `uvm_info(get_name(), $sformatf("Reset during a gap: dropped at pixel %0d", p), UVM_MEDIUM)
                    break;
                end
            end
            vif.drv_cb.data  <= item.pixels[p];
            vif.drv_cb.valid <= 1'b1;
            do @(vif.drv_cb);
            while (vif.drv_cb.ready !== 1'b1 && !in_reset());
            if (in_reset()) begin
                `uvm_info(get_name(), $sformatf("Reset during image: dropped at pixel %0d", p), UVM_MEDIUM)
                break;
            end
        end
        vif.drv_cb.valid <= 1'b0;
    endtask
endclass : pix_driver_cr2
