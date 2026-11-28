//------------------------------------------------------------------------------
// ready_seq: one ready pattern. Set mode/cycles/low_pct before starting.
// When no ready_seq is running, the driver keeps fc_out_ready high.
//------------------------------------------------------------------------------
class ready_seq extends uvm_sequence #(ready_item);
    `uvm_object_utils(ready_seq)

    ready_mode_e mode    = READY_ALWAYS;
    int unsigned cycles  = 1000;
    int unsigned low_pct = 0;

    function new (string name = "ready_seq");
        super.new(name);
    endfunction

    task body();
        req = ready_item::type_id::create("req");
        start_item(req);
        if (!req.randomize() with {
            mode    == local::mode;
            cycles  == local::cycles;
            low_pct == local::low_pct;
        }) `uvm_fatal(get_name(), "Failed to randomize ready_item")
        `uvm_info(get_name(), req.convert2string(), UVM_MEDIUM)
        finish_item(req);
    endtask
endclass : ready_seq
