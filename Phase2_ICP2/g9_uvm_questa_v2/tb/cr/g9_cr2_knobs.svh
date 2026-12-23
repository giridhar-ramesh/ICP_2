//------------------------------------------------------------------------------
// g9_cr2_knobs  (constrained-random round 2, 19 Dec)
//
// Round 1 knobs (scenario, K1 spacing, K2 ready, K3 reset) plus round 2:
//   K4 input gaps   style (none / short 1-3 / long 4-20 / very long 21-500),
//                   where (anywhere / row start or end / last 28 pixels /
//                   right before pixel 783) and how often
//   K6 pixels       px_bias: 25% of the pixels replaced by 0, 127, 128, 129
//                   or 255; pair_mode: a full-white image is sent right
//                   before this one (the image pair that showed B-01)
// K5 (FLATTEN_FIFO_DEPTH) is per run and set by regression_cr2.do.
// The round 1 gap_pct is forced to 0: pix_driver_cr2 makes all gaps itself.
//------------------------------------------------------------------------------
typedef enum { GAP_NONE, GAP_SHORT, GAP_LONG, GAP_VLONG } g9_gap_style_e;
typedef enum { GW_ANY, GW_ROW_EDGE, GW_LAST28, GW_BEFORE_783 } g9_gap_where_e;

class g9_cr2_knobs extends g9_cr_knobs;
    `uvm_object_utils(g9_cr2_knobs)

    // K4
    rand g9_gap_style_e gap_style;
    rand g9_gap_where_e gap_where;
    rand int unsigned   gap_chance;   // % of the allowed pixels that get a gap before them
    // K6
    rand bit            px_bias;
    rand bit            pair_mode;

    constraint c_legal2 {
        gap_chance inside {[0:100]};
        gap_pct == 0;                                  // round 1 gaps off
        (gap_style == GAP_NONE) -> (gap_chance == 0);
        (gap_style != GAP_NONE) -> (gap_chance > 0);
    }

    // K4 mix: burst images get no gaps, trickle images always do
    constraint c_gap2 {
        if (scen == SC_BURST)        soft gap_style == GAP_NONE;
        else if (scen == SC_TRICKLE) soft gap_style dist { GAP_SHORT := 40, GAP_LONG := 30, GAP_VLONG := 30 };
        else soft gap_style dist { GAP_NONE := 30, GAP_SHORT := 30, GAP_LONG := 20, GAP_VLONG := 20 };
        soft gap_where dist { GW_ANY := 50, GW_ROW_EDGE := 20, GW_LAST28 := 20, GW_BEFORE_783 := 10 };
        // keep the total gap time sane: long gaps are rarer
        if (gap_where == GW_BEFORE_783) soft gap_chance == 100;
        else if (gap_style == GAP_SHORT) soft gap_chance inside {[5:90]};
        else if (gap_style == GAP_LONG)  soft gap_chance inside {[2:30]};
        else if (gap_style == GAP_VLONG) soft gap_chance inside {[1:5]};
    }

    // K6 mix
    constraint c_px2 {
        if (scen == SC_CORNER) soft px_bias dist { 0 := 40, 1 := 60 };
        else                   soft px_bias dist { 0 := 80, 1 := 20 };
        soft pair_mode dist { 0 := 80, 1 := 20 };
    }

    // Replaces round 1's c_image (same name = override). Round 1 asked for a
    // soft gap_pct of 5..60 in the trickle scenario, but c_legal2 forces
    // gap_pct to 0, and the solver keeps every soft constraint it can: so it
    // never picked SC_TRICKLE (0 hits in cg_scen, 19 and 23 Dec). Round 2 makes
    // its gaps through gap_style instead, so only the image content is kept.
    constraint c_image {
        if (scen == SC_CORNER) {
            soft use_mnist == 0;
            soft img_type inside {IMG_ZERO, IMG_FULL, IMG_IMPULSE, IMG_STRIPES, IMG_CHECKER, IMG_SPARSE};
        } else {
            soft use_mnist dist { 0 := 85, 1 := 15 };
        }
    }

    function new (string name = "g9_cr2_knobs");
        super.new(name);
    endfunction

    function string convert2string();
        string s = super.convert2string();
        s = {s, $sformatf(" gaps=%s/%s/%0d%%", gap_style.name(), gap_where.name(), gap_chance)};
        if (px_bias)   s = {s, " px_bias"};
        if (pair_mode) s = {s, " after_full_image"};
        return s;
    endfunction
endclass : g9_cr2_knobs
