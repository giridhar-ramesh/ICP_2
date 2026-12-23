//------------------------------------------------------------------------------
// dma_item (grade 4): one package on the 32-bit DMA stream
//
// The test fills in 'images' (one image_t per image) and pkg_size; the driver
// packs 4 pixels per beat, bits [7:0] first, 196 beats per image.
//   pkg_size    value driven on pkg_size_in for the whole package. Normally
//               images.size(); 0 for the pkg_size 0 test
//   n_beats     beats to send; -1 = all of them (196 x images.size()).
//               Fewer beats make a short package (F-IR-22 test)
//   gap_pct     chance (%) of idle cycles (tvalid low) before a beat
//   max_gap     longest such gap in cycles
//   tlast_mode  where tlast goes (F-IR-09: the router must ignore it)
//   timeout     cycles the driver waits for one handshake before it gives up
//               and drops tvalid (0 = wait forever). For the short-package and
//               pkg_size 0 tests, where the router is expected to stop
// Filled in by the driver: timed_out, beats_sent.
//------------------------------------------------------------------------------
typedef enum {
    TLAST_LAST,     // on the last beat of the package (the normal case)
    TLAST_EARLY,    // one beat early, not on the last beat
    TLAST_RANDOM,   // on one random beat
    TLAST_NONE      // never
} tlast_mode_e;

class dma_item extends uvm_sequence_item;
    `uvm_object_utils(dma_item)

    image_t           images [$];
    int unsigned      pkg_size;
    int               n_beats   = -1;
    rand int unsigned gap_pct;
    rand int unsigned max_gap;
    rand tlast_mode_e tlast_mode;
    int unsigned      timeout   = 0;
    string            name_tag  = "";

    // filled in by the driver
    bit               timed_out;
    int unsigned      beats_sent;

    constraint c_gap   { gap_pct <= 100; max_gap inside {[1:50]}; soft gap_pct == 0; soft max_gap == 4; }
    constraint c_tlast { soft tlast_mode == TLAST_LAST; }

    function new (string name = "dma_item");
        super.new(name);
    endfunction

    function int unsigned total_beats();
        int unsigned all = 196 * images.size();
        return (n_beats < 0 || n_beats > all) ? all : n_beats;
    endfunction

    // Beat b of the package: pixels 4b .. 4b+3 of the image stream, first pixel in [7:0]
    function bit [31:0] beat(int unsigned b);
        int unsigned img = b / 196;
        int unsigned p   = (b % 196) * 4;
        return {images[img][p+3], images[img][p+2], images[img][p+1], images[img][p]};
    endfunction

    function string convert2string();
        return $sformatf("package %s pkg_size=%0d images=%0d beats=%0d gap_pct=%0d max_gap=%0d tlast=%s timeout=%0d",
                         name_tag, pkg_size, images.size(), total_beats(), gap_pct, max_gap,
                         tlast_mode.name(), timeout);
    endfunction
endclass : dma_item


//------------------------------------------------------------------------------
// dma_beat_item: what the DMA monitor reports
//   PKG_START  the cycle the router leaves IDLE (busy low, tvalid high,
//              pkg_size_in not 0): pkg_size is the value it latches
//   BEAT       one accepted beat (tvalid && tready)
//------------------------------------------------------------------------------
typedef enum { DMA_PKG_START, DMA_BEAT } dma_ev_e;

class dma_beat_item extends uvm_sequence_item;
    `uvm_object_utils(dma_beat_item)

    dma_ev_e     kind;
    bit [31:0]   data;
    bit          last;
    int unsigned pkg_size;
    int unsigned gap;       // BEAT: idle cycles (tvalid low) before this beat
    time         t;

    function new (string name = "dma_beat_item");
        super.new(name);
    endfunction

    function string convert2string();
        if (kind == DMA_PKG_START) return $sformatf("PKG_START pkg_size=%0d at %0t", pkg_size, t);
        return $sformatf("BEAT %08h tlast=%0b gap=%0d at %0t", data, last, gap, t);
    endfunction
endclass : dma_beat_item
