//------------------------------------------------------------------------------
// reset_item
//
// From a sequence: wait 'delay' cycles, then hold rst_n low for 'length' cycles.
// From the monitor: 'asserted' says whether rst_n just went low (1) or high (0).
//------------------------------------------------------------------------------
class reset_item extends uvm_sequence_item;
    `uvm_object_utils(reset_item)

    rand int unsigned delay;
    rand int unsigned length;
    bit               asserted;

    constraint c_delay  { delay  <= 5000; }
    constraint c_length { length inside {[1:20]}; }

    function new (string name = "reset_item");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("delay=%0d length=%0d asserted=%0b", delay, length, asserted);
    endfunction
endclass : reset_item
