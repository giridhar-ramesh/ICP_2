//------------------------------------------------------------------------------
// ready_item: a fc_out_ready pattern held for 'cycles' clock cycles.
//------------------------------------------------------------------------------
class ready_item extends uvm_sequence_item;
    `uvm_object_utils(ready_item)

    rand ready_mode_e mode;
    rand int unsigned cycles;
    rand int unsigned low_pct;   // READY_RANDOM: chance (%) of low per cycle

    constraint c_cycles { cycles inside {[1:100000000]}; }
    constraint c_low    { low_pct <= 100; }

    function new (string name = "ready_item");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("%s for %0d cycles (low_pct=%0d)", mode.name(), cycles, low_pct);
    endfunction
endclass : ready_item
