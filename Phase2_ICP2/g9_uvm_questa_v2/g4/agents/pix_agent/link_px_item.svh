//------------------------------------------------------------------------------
// link_px_item (grade 4)
//
// One pixel handshake on a pix_if, as seen by the pix monitor. In grade 4 the
// router model compares these, one by one, with the pixels it expects on each
// router-to-core link. 'idx' is the pixel's position in its image (0..783) as
// counted by the monitor.
//------------------------------------------------------------------------------
class link_px_item extends uvm_sequence_item;
    `uvm_object_utils(link_px_item)

    bit [7:0]    data;
    int unsigned core_id;
    int unsigned idx;
    time         t;

    function new (string name = "link_px_item");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("core %0d pixel %0d = %02h at %0t", core_id, idx, data, t);
    endfunction
endclass : link_px_item
