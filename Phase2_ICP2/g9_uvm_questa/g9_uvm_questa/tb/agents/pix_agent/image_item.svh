//------------------------------------------------------------------------------
// image_item
//
// One 784-pixel image plus the input gaps the driver should insert.
// For generated types the pixels are built in post_randomize(). For
// IMG_REAL the sequence fills in 'pixels' itself (e.g. from an MNIST file).
// The pix monitor also uses this item to report what a core accepted.
//------------------------------------------------------------------------------
class image_item extends uvm_sequence_item;
    `uvm_object_utils(image_item)

    rand img_type_e   img_type;
    // Chance in percent of idle cycles (tvalid low) before a pixel
    rand int unsigned gap_pct;
    // Longest gap in cycles
    rand int unsigned max_gap;

    image_t      pixels;
    string       name_tag = "";   // e.g. "mnist6", for log messages
    // Filled in by the monitor
    int unsigned core_id;
    time         last_pixel_time;

    constraint c_gap { gap_pct <= 100; max_gap inside {[1:20]}; soft gap_pct == 0; }

    function new (string name = "image_item");
        super.new(name);
    endfunction

    function void post_randomize();
        int unsigned spots[9] = '{0, 27, 756, 783, 14, 392, 419, 770, 406};
        bit cols = $urandom_range(1);
        if (img_type == IMG_REAL) return;
        for (int p = 0; p < IMG_PIXELS; p++) begin
            int unsigned r = p / IMG_W, c = p % IMG_W;
            case (img_type)
                IMG_RANDOM : pixels[p] = $urandom_range(255);
                IMG_SPARSE : begin
                    int unsigned roll = $urandom_range(99);
                    if (roll < 75)      pixels[p] = 8'd0;
                    else if (roll < 90) pixels[p] = 8'd255;
                    else                pixels[p] = $urandom_range(255);
                end
                IMG_ZERO   : pixels[p] = 8'd0;
                IMG_FULL   : pixels[p] = 8'd255;
                IMG_IMPULSE: pixels[p] = 8'd0;
                IMG_STRIPES: pixels[p] = ((cols ? c : r) % 2) ? 8'd255 : 8'd0;
                IMG_CHECKER: pixels[p] = ((r + c) % 2) ? 8'd255 : 8'd0;
                default    : pixels[p] = 8'd0;
            endcase
        end
        if (img_type == IMG_IMPULSE) pixels[spots[$urandom_range(8)]] = 8'd255;
    endfunction

    function string convert2string();
        return $sformatf("%s %s gap_pct=%0d core=%0d px[0..3]=%02h %02h %02h %02h",
                         img_type.name(), name_tag, gap_pct, core_id,
                         pixels[0], pixels[1], pixels[2], pixels[3]);
    endfunction
endclass : image_item
