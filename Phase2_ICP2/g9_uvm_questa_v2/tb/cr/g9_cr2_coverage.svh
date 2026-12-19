//------------------------------------------------------------------------------
// g9_cr2_coverage  (constrained-random round 2, 19 Dec)
//
// Bins for the round 2 knobs, plus the latency-under-stalls check (F-CO-13).
// Everything is measured at the pins.
//
//   cg_gap_cr       every input gap inside an image (tvalid low between two
//                   pixels of the same image): length 1 / 2-3 / 4-20 / 21-500,
//                   crossed with where the next pixel is (middle, row start,
//                   row end, last 28, pixel 783)
//   cg_px           pixel values accepted by the core: 0, 127, 128, 129, 255
//   cg_pair         a full-white image followed straight by another (B-01 pair)
//   cg_rst_inflight on the first edge of a reset: how many images were taken in
//                   full but had no result yet (0 / 1 / 2+), and whether an
//                   image was half sent
//   cg_rst_twice    a second reset starting within 50 cycles of the last one
//
// Latency under stalls (F-CO-13). A-CO-04 checks latency only for images that
// run alone. Here every image is checked: from the edge its last pixel is
// taken to the edge its result first shows (same count as A-CO-04, 392 for an
// image alone at depth 128 and 512):
//   - lower bound (hard check, UVM_ERROR), only for images sent with no input
//     gaps: a result never comes sooner than LAT_ALONE after the last pixel.
//     With gaps the pipeline keeps up with the input, so less work is left
//     after the last pixel and a shorter latency is correct (first lab run,
//     19 Dec: 57 and 383 cycles for gapped images). A-CO-04 skips gapped
//     images for the same reason.
//   - upper bound: measured and reported only. Latency minus the cycles the
//     image was held back (fc_out_ready low, or an earlier image's result
//     still not out). The first run showed this model is too simple for
//     back-to-back images (706 cycles with nothing held: fc_layer is still
//     busy with the previous image after that result has left), so it is not
//     a check yet; the min/max go in the report.
//------------------------------------------------------------------------------
typedef enum { POS_MIDDLE, POS_ROW_START, POS_ROW_END, POS_LAST28, POS_783 } g9_gap_pos_e;

class g9_cr2_coverage extends uvm_component;
    `uvm_component_utils(g9_cr2_coverage)

    virtual pix_if    pv;
    virtual result_if rv;

    int unsigned LAT_ALONE  = 392;
    int unsigned LAT_MARGIN = 20;

    // latency bookkeeping, one entry per image taken in full and not yet answered
    longint unsigned lp_cyc  [$];   // cycle of its last pixel
    int unsigned     held    [$];   // cycles it was held back so far
    bit              gapped  [$];   // the image had an input gap
    int unsigned     n_lat_gapped;
    int unsigned     n_lat_checked, n_lat_low_err, n_lat_warn;
    int unsigned     lat_min = '1, lat_max = 0, net_min = '1, net_max = 0;

    covergroup cg_gap_cr with function sample(int unsigned len, g9_gap_pos_e pos);
        option.per_instance = 1;
        cp_len : coverpoint len {
            bins one       = {1};
            bins short_gap = {[2:3]};
            bins long_gap  = {[4:20]};
            bins very_long = {[21:500]};
        }
        cp_pos : coverpoint pos;
        x_len_pos : cross cp_len, cp_pos;
    endgroup

    covergroup cg_px with function sample(byte unsigned v);
        option.per_instance = 1;
        cp_v : coverpoint v { bins zero = {0}; bins b127 = {127}; bins b128 = {128}; bins b129 = {129}; bins b255 = {255}; }
    endgroup

    covergroup cg_pair with function sample(bit pair);
        option.per_instance = 1;
        cp_pair : coverpoint pair { bins after_full = {1}; }
    endgroup

    covergroup cg_rst_inflight with function sample(int unsigned pending, bit half_sent);
        option.per_instance = 1;
        cp_pending : coverpoint pending { bins none = {0}; bins one = {1}; bins two_plus = {[2:$]}; }
        cp_half    : coverpoint half_sent;
        x_pend_half : cross cp_pending, cp_half;
    endgroup

    covergroup cg_rst_twice with function sample(bit twice);
        option.per_instance = 1;
        cp_twice : coverpoint twice { bins again_within_50 = {1}; }
    endgroup

    function new (string name, uvm_component parent);
        super.new(name, parent);
        cg_gap_cr       = new();
        cg_px           = new();
        cg_pair         = new();
        cg_rst_inflight = new();
        cg_rst_twice    = new();
    endfunction

    function g9_gap_pos_e pos_of(int unsigned p);
        if (p == 783)       return POS_783;
        if (p >= 756)       return POS_LAST28;
        if (p % 28 == 0)    return POS_ROW_START;
        if (p % 28 == 27)   return POS_ROW_END;
        return POS_MIDDLE;
    endfunction

    task run_phase(uvm_phase phase);
        int unsigned     cnt = 0;        // pixels of the current image accepted
        int unsigned     gap = 0;        // cycles with tvalid low inside the image
        bit              img_gapped = 0; // this image had a gap
        longint unsigned cyc = 0;
        bit              rst_prev = 1;
        longint unsigned last_rst_end = 0;
        bit              seen_rst_end = 0;
        bit              res_prev_valid = 0, res_prev_hs = 0;
        bit              front_blocked;
        forever begin
            @(pv.mon_cb);
            cyc++;

            //---------------- reset ----------------
            if (pv.mon_cb.rst_n !== 1'b1) begin
                if (rst_prev) begin
                    cg_rst_inflight.sample(lp_cyc.size(), cnt > 0);
                    cg_rst_twice.sample(seen_rst_end && (cyc - last_rst_end <= 50));
                end
                rst_prev = 0;
                cnt = 0; gap = 0; img_gapped = 0;
                lp_cyc.delete(); held.delete(); gapped.delete();
                res_prev_valid = 0; res_prev_hs = 0;
                continue;
            end
            if (!rst_prev) begin
                last_rst_end = cyc; seen_rst_end = 1;
            end
            rst_prev = 1;

            //---------------- results: a new one shows ----------------
            if (rv.mon_cb.valid === 1'b1 && (!res_prev_valid || res_prev_hs)) begin
                if (lp_cyc.size() > 0) check_latency(cyc - lp_cyc.pop_front(), held.pop_front(), gapped.pop_front());
            end

            //---------------- held-back cycles for the images still waiting ----------------
            // the front image is held while ready is low; the ones behind it are
            // held for as long as an earlier image's result is still not out
            front_blocked = (rv.mon_cb.ready !== 1'b1);
            foreach (held[i]) if (i > 0 || front_blocked) held[i]++;

            res_prev_valid = (rv.mon_cb.valid === 1'b1);
            res_prev_hs    = (rv.mon_cb.valid === 1'b1) && (rv.mon_cb.ready === 1'b1);

            //---------------- pixels and gaps ----------------
            if (pv.mon_cb.valid === 1'b1) begin
                if (pv.mon_cb.ready === 1'b1) begin
                    if (cnt > 0 && gap > 0) begin
                        cg_gap_cr.sample(gap, pos_of(cnt));
                        img_gapped = 1;
                    end
                    gap = 0;
                    cg_px.sample(pv.mon_cb.data);
                    if (cnt == IMG_PIXELS - 1) begin
                        cnt = 0;
                        lp_cyc.push_back(cyc);
                        held.push_back(0);
                        gapped.push_back(img_gapped);
                        img_gapped = 0;
                    end else cnt++;
                end
            end else if (cnt > 0) gap++;
        end
    endtask

    function void check_latency(longint unsigned lat, int unsigned h, bit gp);
        int unsigned net = (lat > h) ? lat - h : 0;
        n_lat_checked++;
        if (lat < lat_min) lat_min = lat;
        if (lat > lat_max) lat_max = lat;
        if (net < net_min) net_min = net;
        if (net > net_max) net_max = net;
        if (gp) n_lat_gapped++;
        else if (lat < LAT_ALONE) begin
            n_lat_low_err++;
            `uvm_error("F-CO-13", $sformatf("Result came %0d cycles after the last pixel of a gap-free image, sooner than the %0d of an image alone",
                                            lat, LAT_ALONE))
        end
        if (net > LAT_ALONE + LAT_MARGIN) n_lat_warn++;
    endfunction

    function void report_phase(uvm_phase phase);
        $display("");
        $display("================ Random-stimulus coverage (round 2) ================");
        $display("  cg_gap_cr        %6.2f %%", cg_gap_cr.get_inst_coverage());
        $display("  cg_px            %6.2f %%", cg_px.get_inst_coverage());
        $display("  cg_pair          %6.2f %%", cg_pair.get_inst_coverage());
        $display("  cg_rst_inflight  %6.2f %%", cg_rst_inflight.get_inst_coverage());
        $display("  cg_rst_twice     %6.2f %%", cg_rst_twice.get_inst_coverage());
        $display("---------------- latency under stalls (F-CO-13) ----------------");
        if (n_lat_checked == 0) $display("  no image checked");
        else begin
            $display("  images checked          : %0d", n_lat_checked);
            $display("  latency, min / max      : %0d / %0d cycles (alone: %0d)", lat_min, lat_max, LAT_ALONE);
            $display("  minus held, min / max   : %0d / %0d cycles", net_min, net_max);
            $display("  with input gaps (no lower-bound check): %0d", n_lat_gapped);
            $display("  gap-free and sooner than alone (ERR)  : %0d", n_lat_low_err);
            $display("  minus held above %0d + %0d (info only) : %0d", LAT_ALONE, LAT_MARGIN, n_lat_warn);
        end
        $display("=====================================================================");
    endfunction
endclass : g9_cr2_coverage
