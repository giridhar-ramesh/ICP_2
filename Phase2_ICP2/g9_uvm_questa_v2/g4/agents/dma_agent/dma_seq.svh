//------------------------------------------------------------------------------
// dma_seq: sends one package. The test fills in the fields, then start().
//------------------------------------------------------------------------------
class dma_seq extends uvm_sequence #(dma_item);
    `uvm_object_utils(dma_seq)

    image_t      images [$];
    int          pkg_size   = -1;          // -1: images.size()
    int          n_beats    = -1;
    int unsigned gap_pct    = 0;
    int unsigned max_gap    = 4;
    tlast_mode_e tlast_mode = TLAST_LAST;
    int unsigned timeout    = 0;
    string       name_tag   = "";

    // driver feedback, copied back after the package
    bit          timed_out;
    int unsigned beats_sent;

    function new (string name = "dma_seq");
        super.new(name);
    endfunction

    task body();
        req = dma_item::type_id::create("req");
        start_item(req);
        if (!req.randomize() with {
            gap_pct    == local::gap_pct;
            max_gap    == local::max_gap;
            tlast_mode == local::tlast_mode;
        }) `uvm_fatal(get_name(), "Failed to randomize dma_item")
        req.images   = images;
        req.pkg_size = (pkg_size < 0) ? images.size() : pkg_size;
        req.n_beats  = n_beats;
        req.timeout  = timeout;
        req.name_tag = name_tag;
        `uvm_info(get_name(), {"Sending ", req.convert2string()}, UVM_LOW)
        finish_item(req);
        timed_out  = req.timed_out;
        beats_sent = req.beats_sent;
    endtask
endclass : dma_seq
