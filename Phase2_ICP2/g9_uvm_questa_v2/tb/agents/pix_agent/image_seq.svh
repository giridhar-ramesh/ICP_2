//------------------------------------------------------------------------------
// image_seq
//
// Sends one image to the pix driver.
//   - Set 'use_pixels' and 'pixels' to send a fixed image (e.g. MNIST).
//   - Otherwise set 'img_type' (or leave it random) and the item builds one.
// 'gap_pct' sets the chance of idle cycles before each pixel.
//------------------------------------------------------------------------------
class image_seq extends uvm_sequence #(image_item);
    `uvm_object_utils(image_seq)

    bit          use_pixels = 0;
    image_t      pixels;
    string       name_tag   = "";
    bit          fix_type   = 0;
    img_type_e   img_type   = IMG_RANDOM;
    int unsigned gap_pct    = 0;

    function new (string name = "image_seq");
        super.new(name);
    endfunction

    task body();
        req = image_item::type_id::create("req");
        start_item(req);
        if (!req.randomize() with {
            gap_pct == local::gap_pct;
            if (local::use_pixels) img_type == IMG_REAL;
            else img_type != IMG_REAL;
            if (local::fix_type && !local::use_pixels) img_type == local::img_type;
        }) `uvm_fatal(get_name(), "Failed to randomize image_item")
        if (use_pixels) req.pixels = pixels;
        req.name_tag = name_tag;
        `uvm_info(get_name(), {"Sending image: ", req.convert2string()}, UVM_MEDIUM)
        finish_item(req);
    endtask
endclass : image_seq
