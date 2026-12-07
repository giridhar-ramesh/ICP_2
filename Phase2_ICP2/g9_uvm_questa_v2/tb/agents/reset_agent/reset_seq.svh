//------------------------------------------------------------------------------
// reset_seq
//
// One reset. The test sets delay/length with randomize() with {...}.
//------------------------------------------------------------------------------
class reset_seq extends uvm_sequence #(reset_item);
    `uvm_object_utils(reset_seq)

    rand int unsigned delay;
    rand int unsigned length;

    constraint c_delay  { soft delay  == 0; }
    constraint c_length { soft length == 10; length inside {[1:20]}; }

    function new (string name = "reset_seq");
        super.new(name);
    endfunction

    task body();
        req = reset_item::type_id::create("req");
        start_item(req);
        if (!req.randomize() with { delay == local::delay; length == local::length; })
            `uvm_fatal(get_name(), "Failed to randomize reset_item")
        finish_item(req);
    endtask
endclass : reset_seq
