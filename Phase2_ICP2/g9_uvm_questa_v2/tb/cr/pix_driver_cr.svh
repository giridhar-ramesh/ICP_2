//------------------------------------------------------------------------------
// pix_driver_cr  (constrained-random round 1, 18 Dec)
//
// pix_driver with safe reset handling for random resets. The original driver
// only looks at reset while it waits for a handshake. With random resets and
// input gaps that is not enough:
//   - a reset during an idle gap: the original raises tvalid for the next
//     pixel while rst_n is still low (assertion AX-09 would fire on our own
//     driver, not on the DUT)
//   - a reset that starts and ends inside a gap: the original carries on with
//     the rest of the image after the reset
// This driver watches rst_n every cycle and drops the rest of the image as
// soon as a reset has been seen. Everything else is the same as pix_driver.
//
// g9_cr_test swaps it in with a factory override; pix_driver.svh and every
// other test are unchanged. (pix_driver::drive_image is not virtual, so this
// class also has its own run_phase.)
//------------------------------------------------------------------------------
class pix_driver_cr extends pix_driver;
    `uvm_component_utils(pix_driver_cr)

    bit rst_seen = 0;   // set by the watcher whenever rst_n is sampled low

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    // Reset seen since the image started, or sampled low on this edge
    // (checks both, so the order of the two processes on an edge does not matter)
    function bit in_reset();
        return rst_seen || (vif.drv_cb.rst_n !== 1'b1);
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
            drive_image_cr(req);
            seq_item_port.item_done();
        end
    endtask

    task drive_image_cr(image_item item);
        if ($time != last_edge) @(vif.drv_cb);
        while (vif.drv_cb.rst_n !== 1'b1) @(vif.drv_cb);
        rst_seen = 0;
        for (int p = 0; p < IMG_PIXELS; p++) begin
            if (item.gap_pct > 0 && $urandom_range(99) < item.gap_pct) begin
                vif.drv_cb.valid <= 1'b0;
                repeat ($urandom_range(item.max_gap, 1)) @(vif.drv_cb);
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
endclass : pix_driver_cr
