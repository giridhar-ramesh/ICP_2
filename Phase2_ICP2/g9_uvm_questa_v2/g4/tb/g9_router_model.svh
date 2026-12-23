//------------------------------------------------------------------------------
// g9_router_model (grade 4): router reference model and routing check
//
// Checking layer 1 of the grade 4 plan: did the right pixels reach the right
// core, in order? It needs no CNN model, because the router only moves bytes.
//
//   1. The DMA monitor reports every accepted beat and, separately, pkg_size on
//      the cycle the router leaves IDLE (PKG_START). Beats wait in beat_q until
//      their package's size is known. Beats are given to packages by counting
//      (196 x pkg_size per package), not by the latch cycle: for back-to-back
//      packages the router takes the next package's first beat one cycle
//      BEFORE it latches the next pkg_size (measured 19 Dec).
//   2. Each beat becomes 4 pixels: bits [7:0] first, then [15:8], [23:16], [31:24].
//   3. Every 196 beats close one image. Image i of a package goes to core
//      i mod num_cores; image 0 of every package goes to core 0.
//   4. That fills one expected-pixel queue per core. Every pixel a core accepts
//      (pix monitor, ap_px) goes into an actual queue; the two are compared
//      pair by pair as soon as both have one, so the order in which the
//      monitors report within a clock cycle does not matter. A lost, extra,
//      swapped or misrouted pixel is reported at its package, image and pixel.
//   5. Package check: when every pixel of a package has been compared, the
//      images per core must equal the expected split of pkg_size.
//   6. Reset empties every queue. A package cut by a reset is closed there and
//      its split is not checked (counted as "cut by reset").
//   tlast is ignored, as the RTL does (F-IR-09); its position is only logged.
//
// At the end (check_phase) nothing may be left: no beat without a package, no
// unfinished package, no expected or actual pixel without its partner.
// Tests that leave a package open on purpose (short package, pkg_size 0) set
// expect_open = 1; open beats are then reported as info, not as an error.
//------------------------------------------------------------------------------
`uvm_analysis_imp_decl(_rm_dma)
`uvm_analysis_imp_decl(_rm_rst)

typedef struct {
    bit [7:0]    v;
    int unsigned pkg;    // package number since start of test (1, 2, ...)
    int unsigned img;    // image index inside the package (0 ..)
    int unsigned px;     // pixel index inside the image (0 .. 783)
} g9_rm_exp_t;

typedef struct {
    bit [7:0]    v;
    time         t;
} g9_rm_act_t;

typedef struct {
    int unsigned size;
    int unsigned px_done;                 // pixels compared so far
    int unsigned imgs_on_core [MAX_CORES];// images completed per core
    int unsigned errors;
} g9_rm_pkg_t;


// Forward-declared listener: one per core, passes link pixels to the model
typedef class g9_router_model;

class g9_link_listener extends uvm_subscriber #(link_px_item);
    `uvm_component_utils(g9_link_listener)
    int unsigned      core;
    g9_router_model m_model;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void write(link_px_item t);
        m_model.write_link(core, t);
    endfunction
endclass : g9_link_listener


class g9_router_model extends uvm_component;
    `uvm_component_utils(g9_router_model)

    uvm_analysis_imp_rm_dma #(dma_beat_item, g9_router_model) dma_imp;
    uvm_analysis_imp_rm_rst #(reset_item,    g9_router_model) rst_imp;
    g9_link_listener m_link [MAX_CORES];

    int unsigned num_cores   = 2;
    bit          expect_open = 0;     // set by tests that leave a package open on purpose
    int unsigned max_errors  = 20;    // pixel mismatches printed in full; the rest only counted

    // Package bookkeeping
    int unsigned pkg_q  [$];          // latched sizes waiting for their beats
    bit [31:0]   beat_q [$];          // accepted beats not yet given to a package
    bit          active;              // a package is taking beats
    int unsigned cur_pkg;             // number of that package
    int unsigned cur_beat;            // beats of it handled so far
    int unsigned cur_beats_total;
    g9_rm_pkg_t  pkgs [int unsigned];
    int          tlast_beat [int unsigned];   // package -> beat index where tlast came (-1 none)

    // Per core
    g9_rm_exp_t  exp_q [MAX_CORES][$];
    g9_rm_act_t  act_q [MAX_CORES][$];
    bit          extra_reported [MAX_CORES];

    // Counters
    int unsigned n_beats, n_pkg_started, n_pkg_ok, n_pkg_bad, n_pkg_cut;
    int unsigned n_px_ok, n_px_err, n_resets;
    int unsigned n_px_core [MAX_CORES];

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        dma_imp = new("dma_imp", this);
        rst_imp = new("rst_imp", this);
        for (int k = 0; k < num_cores; k++) begin
            m_link[k] = g9_link_listener::type_id::create($sformatf("m_link%0d", k), this);
            m_link[k].core    = k;
            m_link[k].m_model = this;
        end
    endfunction

    //--------------------------------------------------------------------------
    // Inputs
    //--------------------------------------------------------------------------
    function void write_rm_dma(dma_beat_item t);
        if (t.kind == DMA_PKG_START) begin
            pkg_q.push_back(t.pkg_size);
            `uvm_info(get_name(), $sformatf("Router latched pkg_size %0d at %0t", t.pkg_size, t.t), UVM_MEDIUM)
        end else begin
            n_beats++;
            beat_q.push_back(t.data);
            if (t.last) begin
                // position of tlast, for the log only (the RTL ignores tlast)
                int unsigned pos = active ? cur_beat + beat_q.size() - 1 : beat_q.size() - 1;
                int unsigned p   = active ? cur_pkg : cur_pkg + 1;
                tlast_beat[p] = pos;
            end
        end
        advance();
    endfunction

    function void write_link(int unsigned core, link_px_item t);
        g9_rm_act_t a;
        a.v = t.data;
        a.t = t.t;
        act_q[core].push_back(a);
        n_px_core[core]++;
        compare(core);
        // Pixels with nothing to explain them: misrouted or extra
        if (act_q[core].size() > 8 && !extra_reported[core] && beat_q.size() == 0 && pkg_q.size() == 0) begin
            extra_reported[core] = 1;
            `uvm_error(get_name(), $sformatf("Core %0d is receiving pixels the router model did not expect (%0d so far, latest %s)",
                                             core, act_q[core].size(), t.convert2string()))
        end
    endfunction

    function void write_rm_rst(reset_item t);
        if (!t.asserted) return;
        n_resets++;
        if (active || beat_q.size() > 0 || pending_px() > 0) begin
            if (active) begin
                n_pkg_cut++;
                `uvm_info(get_name(), $sformatf("Reset: package #%0d cut after %0d of %0d beats; its split is not checked (%0d pixels still queued)",
                                                cur_pkg, cur_beat, cur_beats_total, pending_px()), UVM_LOW)
            end else
                `uvm_info(get_name(), $sformatf("Reset: dropping %0d beats and %0d queued pixels",
                                                beat_q.size(), pending_px()), UVM_LOW)
        end
        if (active && pkgs.exists(cur_pkg)) pkgs.delete(cur_pkg);
        // packages already complete on the DMA side but not yet delivered are cut too
        n_pkg_cut += pkgs.size();
        pkgs.delete();
        active = 0;
        pkg_q.delete();
        beat_q.delete();
        foreach (exp_q[k]) exp_q[k].delete();
        foreach (act_q[k]) act_q[k].delete();
        foreach (extra_reported[k]) extra_reported[k] = 0;
    endfunction

    //--------------------------------------------------------------------------
    // Model
    //--------------------------------------------------------------------------
    // Give waiting beats to packages and turn them into expected pixels
    function void advance();
        forever begin
            if (!active && pkg_q.size() > 0) begin
                g9_rm_pkg_t r;
                cur_pkg++;
                n_pkg_started++;
                r.size          = pkg_q.pop_front();
                cur_beat        = 0;
                cur_beats_total = 196 * r.size;
                active          = 1;
                pkgs[cur_pkg]   = r;
                if (!tlast_beat.exists(cur_pkg)) tlast_beat[cur_pkg] = -1;
                `uvm_info(get_name(), $sformatf("Package #%0d starts: pkg_size %0d, %0d beats", cur_pkg, r.size, cur_beats_total), UVM_LOW)
            end else if (active && beat_q.size() > 0) begin
                bit [31:0]   d    = beat_q.pop_front();
                int unsigned img  = cur_beat / 196;
                int unsigned core = img % num_cores;
                for (int b = 0; b < 4; b++) begin
                    g9_rm_exp_t e;
                    e.v   = d[8*b +: 8];
                    e.pkg = cur_pkg;
                    e.img = img;
                    e.px  = (cur_beat % 196) * 4 + b;
                    exp_q[core].push_back(e);
                end
                cur_beat++;
                if (cur_beat == cur_beats_total) begin
                    active = 0;
                    if (tlast_beat[cur_pkg] != int'(cur_beats_total) - 1)
                        `uvm_info(get_name(), $sformatf("Package #%0d: tlast came on beat %0d, last beat is %0d (router ignores tlast, F-IR-09)",
                                                        cur_pkg, tlast_beat[cur_pkg], cur_beats_total - 1), UVM_LOW)
                end
                compare(core);
            end else
                break;
        end
    endfunction

    // Compare expected and actual pixels of one core, pair by pair
    function void compare(int unsigned core);
        while (exp_q[core].size() > 0 && act_q[core].size() > 0) begin
            g9_rm_exp_t e = exp_q[core].pop_front();
            g9_rm_act_t a = act_q[core].pop_front();
            if (a.v == e.v) n_px_ok++;
            else begin
                n_px_err++;
                if (pkgs.exists(e.pkg)) pkgs[e.pkg].errors++;
                if (n_px_err <= max_errors)
                    `uvm_error(get_name(), $sformatf("ROUTING MISMATCH core %0d, package #%0d image %0d pixel %0d (row %0d col %0d): expected %02h, got %02h at %0t",
                                                     core, e.pkg, e.img, e.px, e.px / IMG_W, e.px % IMG_W, e.v, a.v, a.t))
                else if (n_px_err == max_errors + 1)
                    `uvm_error(get_name(), "More routing mismatches: only counted from here on")
            end
            if (pkgs.exists(e.pkg)) begin
                pkgs[e.pkg].px_done++;
                if (e.px == IMG_PIXELS - 1) pkgs[e.pkg].imgs_on_core[core]++;
                if (pkgs[e.pkg].px_done == pkgs[e.pkg].size * IMG_PIXELS) check_package(e.pkg);
            end
        end
    endfunction

    // Expected number of images on core k for a package of size s
    function int unsigned split(int unsigned s, int unsigned k);
        return (s / num_cores) + ((k < (s % num_cores)) ? 1 : 0);
    endfunction

    function void check_package(int unsigned p);
        g9_rm_pkg_t r = pkgs[p];
        string      got = "", want = "";
        bit         ok  = (r.errors == 0);
        for (int k = 0; k < num_cores; k++) begin
            got  = {got,  $sformatf("%0d ", r.imgs_on_core[k])};
            want = {want, $sformatf("%0d ", split(r.size, k))};
            if (r.imgs_on_core[k] != split(r.size, k)) ok = 0;
        end
        if (ok) begin
            n_pkg_ok++;
            `uvm_info(get_name(), $sformatf("PACKAGE OK #%0d: pkg_size %0d, images per core %s(cores 0..%0d), every pixel routed correctly",
                                            p, r.size, got, num_cores - 1), UVM_LOW)
        end else begin
            n_pkg_bad++;
            `uvm_error(get_name(), $sformatf("PACKAGE FAIL #%0d: pkg_size %0d, images per core %s, expected %s, %0d pixel mismatches",
                                             p, r.size, got, want, r.errors))
        end
        pkgs.delete(p);
    endfunction

    //--------------------------------------------------------------------------
    // Status for the tests
    //--------------------------------------------------------------------------
    function int unsigned pending_px();
        int unsigned n = 0;
        for (int k = 0; k < MAX_CORES; k++) n += exp_q[k].size() + act_q[k].size();
        return n;
    endfunction

    // A package started or beats accepted that have not all been delivered
    function bit open_package();
        return active || pkg_q.size() > 0 || beat_q.size() > 0 || pkgs.size() > 0;
    endfunction

    function bit idle();
        return pending_px() == 0 && !open_package();
    endfunction

    //--------------------------------------------------------------------------
    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (!expect_open) begin
            if (active)
                `uvm_error(get_name(), $sformatf("Package #%0d never finished: %0d of %0d beats accepted", cur_pkg, cur_beat, cur_beats_total))
            if (beat_q.size() > 0)
                `uvm_error(get_name(), $sformatf("%0d beats accepted that belong to no package", beat_q.size()))
            if (pkg_q.size() > 0)
                `uvm_error(get_name(), $sformatf("%0d packages latched that never got a beat", pkg_q.size()))
        end else if (open_package())
            `uvm_info(get_name(), $sformatf("Package left open, as this test expects: %0d of %0d beats, %0d beats unassigned",
                                            cur_beat, cur_beats_total, beat_q.size()), UVM_LOW)
        for (int k = 0; k < num_cores; k++) begin
            if (exp_q[k].size() > 0)
                `uvm_error(get_name(), $sformatf("Core %0d never received %0d expected pixels (first: package #%0d image %0d pixel %0d)",
                                                 k, exp_q[k].size(), exp_q[k][0].pkg, exp_q[k][0].img, exp_q[k][0].px))
            if (act_q[k].size() > 0)
                `uvm_error(get_name(), $sformatf("Core %0d received %0d pixels the router model did not expect", k, act_q[k].size()))
        end
        $display("*****************************************************");
        $display("Router model (%0d cores)", num_cores);
        $display("DMA beats accepted            : %0d", n_beats);
        $display("Packages started              : %0d", n_pkg_started);
        $display("  complete and correct        : %0d", n_pkg_ok);
        $display("  FAILED                      : %0d", n_pkg_bad);
        $display("  cut by reset                : %0d", n_pkg_cut);
        $display("Pixels routed correctly       : %0d", n_px_ok);
        $display("ROUTING MISMATCHES            : %0d", n_px_err);
        for (int k = 0; k < num_cores; k++)
            $display("  pixels seen on core %0d       : %0d", k, n_px_core[k]);
        $display("Resets seen                   : %0d", n_resets);
        $display("*****************************************************");
    endfunction
endclass : g9_router_model
