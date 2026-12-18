//------------------------------------------------------------------------------
// g9_cr_knobs  (constrained-random round 1, 18 Dec)
//
// Everything the random test decides for one image, picked by the constraint
// solver. Round 1 knobs (see "Constrained-random plan: grade 3 bench"):
//   K1 spacing   idle cycles between the previous image and this one
//   K2 ready     fc_out_ready pattern started with this image
//   K3 reset     an optional reset aimed at an FSM state or a stall
//   plus the existing image type and input-gap knobs (round 2 replaces gaps)
//
// Rules:
//   - hard constraints say only what is legal
//   - the mix is set with soft dist weights, so a test can change it with
//     randomize() with {...} or a +plusarg, and every value comes from the seed
//   - the scenario is picked first; it narrows the other knobs
//------------------------------------------------------------------------------
typedef enum { SC_BURST, SC_TRICKLE, SC_STALL, SC_RESET, SC_CORNER } g9_scen_e;
typedef enum { RDY_HIGH, RDY_RAND, RDY_BURST } g9_rdy_e;
typedef enum { CR_RST_NONE, CR_RST_MID_IMAGE, CR_RST_CONV_ROUND1, CR_RST_FC_WAIT,
               CR_RST_FC_COMPUTE, CR_RST_FC_DONE, CR_RST_L6_STALL, CR_RST_L7_STALL } g9_rst_target_e;

class g9_cr_knobs extends uvm_object;
    `uvm_object_utils(g9_cr_knobs)

    // Scenario for this image
    rand g9_scen_e       scen;
    // K1
    rand int unsigned    spacing;
    // K2
    rand g9_rdy_e        rdy_mode;
    rand int unsigned    low_pct;        // RDY_RAND: chance (%) of ready low each cycle
    rand int unsigned    rand_len;       // RDY_RAND: how long the pattern lasts
    rand int unsigned    burst_low;      // RDY_BURST: cycles low per burst
    rand int unsigned    burst_high;     // RDY_BURST: cycles high between bursts
    rand int unsigned    burst_count;    // RDY_BURST: number of bursts
    // K3
    rand g9_rst_target_e rst_target;
    rand int unsigned    rst_offset;     // extra cycles after the target is seen
    rand int unsigned    rst_len;
    rand bit             rst_twice;
    rand int unsigned    rst_gap;        // cycles between the two resets
    // Image
    rand bit             use_mnist;
    rand int unsigned    mnist_idx;      // 0 -> mnist0, 1 -> mnist1, 2 -> mnist6
    rand img_type_e      img_type;
    rand int unsigned    gap_pct;        // chance (%) of an idle gap before a pixel (1..20 cycles)

    //---------------- legal values (hard) ----------------
    constraint c_legal {
        spacing     inside {[0:3000]};
        low_pct     inside {[10:60]};
        rand_len    inside {[100:5000]};
        burst_low   inside {[1:30000]};
        burst_high  inside {[1:200]};
        burst_count inside {[1:3]};
        rst_offset  inside {[0:4]};
        rst_len     inside {[1:20]};
        rst_gap     inside {[1:50]};
        mnist_idx   inside {[0:2]};
        img_type    != IMG_REAL;
        gap_pct     inside {[0:60]};
    }

    //---------------- the mix (soft) ----------------
    constraint c_scen_mix {
        soft scen dist { SC_BURST := 25, SC_TRICKLE := 15, SC_STALL := 25, SC_RESET := 20, SC_CORNER := 15 };
    }

    // K1: spacing per scenario
    constraint c_spacing {
        if (scen == SC_BURST)        soft spacing == 0;
        else if (scen == SC_TRICKLE) soft spacing dist { [388:396] :/ 20, [397:3000] :/ 80 };
        else if (scen == SC_STALL)   soft spacing inside {[0:391]};
        else soft spacing dist { 0 := 30, [1:387] :/ 35, [388:396] :/ 10, [397:3000] :/ 25 };
    }

    // K2: ready pattern per scenario
    constraint c_ready {
        if (scen == SC_BURST)        soft rdy_mode dist { RDY_HIGH := 50, RDY_RAND := 50 };
        else if (scen == SC_TRICKLE) soft rdy_mode dist { RDY_HIGH := 70, RDY_RAND := 30 };
        else if (scen == SC_STALL)   soft rdy_mode == RDY_BURST;
        else soft rdy_mode dist { RDY_HIGH := 25, RDY_RAND := 35, RDY_BURST := 40 };
        soft burst_low dist { [1:10] :/ 30, [11:999] :/ 40, [1000:30000] :/ 30 };
        soft burst_count dist { 1 := 60, 2 := 25, 3 := 15 };
    }

    // K3: reset only in the reset scenario, all targets equally likely
    constraint c_reset {
        if (scen == SC_RESET) {
            soft rst_target dist { CR_RST_MID_IMAGE := 1, CR_RST_CONV_ROUND1 := 1, CR_RST_FC_WAIT := 1,
                                   CR_RST_FC_COMPUTE := 1, CR_RST_FC_DONE := 1,
                                   CR_RST_L6_STALL := 1, CR_RST_L7_STALL := 1 };
        } else {
            soft rst_target == CR_RST_NONE;
        }
        // A reset aimed at a stall needs a stall: hold ready low long enough
        if (rst_target inside {CR_RST_L6_STALL, CR_RST_L7_STALL}) {
            rdy_mode == RDY_BURST;
            burst_low >= 2000;
        }
        soft rst_len dist { 1 := 30, [2:5] :/ 40, [6:20] :/ 30 };
        soft rst_twice dist { 0 := 90, 1 := 10 };
    }

    // Image content and input gaps
    constraint c_image {
        if (scen == SC_CORNER) {
            soft use_mnist == 0;
            soft img_type inside {IMG_ZERO, IMG_FULL, IMG_IMPULSE, IMG_STRIPES, IMG_CHECKER, IMG_SPARSE};
        } else {
            soft use_mnist dist { 0 := 85, 1 := 15 };
        }
        if (scen == SC_TRICKLE) soft gap_pct inside {[5:60]};
        else if (scen == SC_BURST) soft gap_pct == 0;
        else soft gap_pct dist { 0 := 70, [1:30] :/ 30 };
    }

    function new (string name = "g9_cr_knobs");
        super.new(name);
    endfunction

    function string mnist_name();
        case (mnist_idx)
            0:       return "mnist0";
            1:       return "mnist1";
            default: return "mnist6";
        endcase
    endfunction

    // One line per image in the log
    function string convert2string();
        string s;
        s = $sformatf("scen=%s spacing=%0d image=%s gap_pct=%0d ready=%s",
                      scen.name(), spacing, use_mnist ? mnist_name() : img_type.name(), gap_pct, rdy_mode.name());
        case (rdy_mode)
            RDY_RAND : s = {s, $sformatf("(low_pct=%0d len=%0d)", low_pct, rand_len)};
            RDY_BURST: s = {s, $sformatf("(%0d x low %0d / high %0d)", burst_count, burst_low, burst_high)};
            default  : ;
        endcase
        if (rst_target != CR_RST_NONE)
            s = {s, $sformatf(" reset=%s(+%0d, len %0d%s)", rst_target.name(), rst_offset, rst_len,
                              rst_twice ? $sformatf(", again after %0d", rst_gap) : "")};
        return s;
    endfunction
endclass : g9_cr_knobs
