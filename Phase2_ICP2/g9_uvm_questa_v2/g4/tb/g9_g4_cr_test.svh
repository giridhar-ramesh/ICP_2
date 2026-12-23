//------------------------------------------------------------------------------
// Grade 4 constrained-random test (plan section 7)
//
// Same approach as grade 3: the constraint solver picks a set of knobs per
// package, hard constraints only say what is legal, the mix is set with soft
// dist weights, and every value comes from the seed (-sv_seed). One line per
// package in the log says what was picked, so a failing seed can be read back.
//
// g9_g4_knobs, per package
//   K1 pkg_size    1 / 2 / 3 / 4-5 / 6-20 images        15/20/15/20/30
//   K2 images      each image: MNIST sample, a generated type (random,
//                  sparse, zero, full, impulse, stripes, checker), or a
//                  generated one with 25% corner pixels (0/127/128/129/255)
//   K3 DMA gaps    none / 1-3 / 4-20 / 21-50 cycles        40/30/15/15
//   K4 tlast       last beat / early / random beat / none   70/10/10/10
//   K5 core ready  per core: high / random low / held low (a stall)
//                  50/30/20; a long stall (3000+ cycles) asks for a package of
//                  at least 2N+2 images so the router really blocks
//   K6 spacing     cycles before the package: 0 (back to back) / 1-50 /
//                  51-3000                                 40/30/30
//   K7 reset       none 85; else idle / mid-beat / image boundary /
//                  mid-package / during a core stall, equal weights
//
// Checks are the bench's usual ones on every package: router model (every
// byte, every core, round robin from core 0), scoreboard (+-1 per score),
// router SVA, core SVA, L-DMA rules. After a reset the test also checks the
// router is idle and every core ready (check_after_reset).
//
// Plusargs
//   +G4_PKGS=<n>     packages (default 25)
//   +G4_RST_OFF      no resets
//   +G4_STALL_OFF    fc_out_ready always high
//------------------------------------------------------------------------------
typedef enum { G4K_GAP_NONE, G4K_GAP_SHORT, G4K_GAP_MID, G4K_GAP_LONG } g4k_gap_e;
typedef enum { G4K_RDY_HIGH, G4K_RDY_RAND, G4K_RDY_LOW } g4k_rdy_e;
typedef enum { G4K_RST_NONE, G4K_RST_IDLE, G4K_RST_MID_BEAT, G4K_RST_BOUNDARY,
               G4K_RST_MID_PKG, G4K_RST_STALL } g4k_rst_e;
typedef enum { G4K_IMG_MNIST, G4K_IMG_GEN, G4K_IMG_BIASED } g4k_img_e;

class g9_g4_knobs extends uvm_object;
    `uvm_object_utils(g9_g4_knobs)

    int unsigned       n_cores = 2;          // set by the test before randomize()

    // K1
    rand int unsigned  pkg_size;
    // K2 (per image, MAX 20)
    rand g4k_img_e     img_kind [20];
    rand img_type_e    img_type [20];
    rand int unsigned  mnist_idx[20];
    // K3
    rand g4k_gap_e     gap_style;
    rand int unsigned  gap_pct;
    rand int unsigned  max_gap;
    // K4
    rand tlast_mode_e  tlast;
    // K5 (per core)
    rand g4k_rdy_e     rdy      [MAX_CORES];
    rand int unsigned  rdy_len  [MAX_CORES];
    rand int unsigned  rdy_pct  [MAX_CORES];
    // K6
    rand int unsigned  spacing;
    // K7
    rand g4k_rst_e     rst;
    rand int unsigned  rst_frac;             // where in the package, in % of its pixels
    rand int unsigned  rst_len;

    //---------------- legal values (hard) ----------------
    constraint c_legal {
        pkg_size inside {[1:20]};
        foreach (img_type[i])  img_type[i] != IMG_REAL;
        foreach (mnist_idx[i]) mnist_idx[i] inside {[0:2]};
        gap_pct  inside {[0:100]};
        max_gap  inside {[1:50]};
        foreach (rdy_len[k]) rdy_len[k] inside {[100:30000]};
        foreach (rdy_pct[k]) rdy_pct[k] inside {[10:60]};
        spacing  inside {[0:3000]};
        rst_frac inside {[1:99]};
        rst_len  inside {[1:20]};
        // cores that do not exist stay ready
        foreach (rdy[k]) if (k >= n_cores) rdy[k] == G4K_RDY_HIGH;
    }

    //---------------- the mix (soft) ----------------
    constraint c_size {
        soft pkg_size dist { 1 := 15, 2 := 20, 3 := 15, [4:5] :/ 20, [6:20] :/ 30 };
    }

    constraint c_images {
        foreach (img_kind[i]) soft img_kind[i] dist { G4K_IMG_MNIST := 25, G4K_IMG_GEN := 60, G4K_IMG_BIASED := 15 };
        foreach (img_type[i]) soft img_type[i] dist { IMG_RANDOM := 20, IMG_SPARSE := 15, IMG_ZERO := 15, IMG_FULL := 10,
                                                      IMG_IMPULSE := 20, IMG_STRIPES := 10, IMG_CHECKER := 10 };
    }

    constraint c_gaps {
        soft gap_style dist { G4K_GAP_NONE := 40, G4K_GAP_SHORT := 30, G4K_GAP_MID := 15, G4K_GAP_LONG := 15 };
        (gap_style == G4K_GAP_NONE)  -> (gap_pct == 0);
        (gap_style == G4K_GAP_SHORT) -> (max_gap inside {[1:3]}   && gap_pct inside {[5:60]});
        (gap_style == G4K_GAP_MID)   -> (max_gap inside {[4:20]}  && gap_pct inside {[2:20]});
        (gap_style == G4K_GAP_LONG)  -> (max_gap inside {[21:50]} && gap_pct inside {[1:5]});
    }

    constraint c_tlast {
        soft tlast dist { TLAST_LAST := 70, TLAST_EARLY := 10, TLAST_RANDOM := 10, TLAST_NONE := 10 };
    }

    constraint c_ready {
        foreach (rdy[k]) if (k < n_cores) soft rdy[k] dist { G4K_RDY_HIGH := 50, G4K_RDY_RAND := 30, G4K_RDY_LOW := 20 };
        foreach (rdy_len[k]) {
            if (rdy[k] == G4K_RDY_LOW) soft rdy_len[k] dist { [100:2999] :/ 40, [3000:30000] :/ 60 };
            else                        soft rdy_len[k] inside {[500:5000]};
        }
        // a long stall on any core: make the package long enough to block the router
        foreach (rdy[k]) if (rdy[k] == G4K_RDY_LOW && rdy_len[k] >= 3000) pkg_size >= 2 * n_cores + 2;
    }

    constraint c_spacing {
        soft spacing dist { 0 := 40, [1:50] :/ 30, [51:3000] :/ 30 };
    }

    constraint c_reset {
        soft rst dist { G4K_RST_NONE := 85, G4K_RST_IDLE := 3, G4K_RST_MID_BEAT := 3, G4K_RST_BOUNDARY := 3,
                        G4K_RST_MID_PKG := 3, G4K_RST_STALL := 3 };
        // an image boundary needs a second image; a stall needs a held-low core
        (rst == G4K_RST_BOUNDARY) -> (pkg_size >= 2);
        (rst == G4K_RST_STALL)    -> (rdy[0] == G4K_RDY_LOW && rdy_len[0] >= 3000);
        soft rst_len dist { 1 := 30, [2:5] :/ 40, [6:20] :/ 30 };
    }

    function new (string name = "g9_g4_knobs");
        super.new(name);
    endfunction

    function string mnist_name(int unsigned i);
        case (mnist_idx[i])
            0:       return "mnist0";
            1:       return "mnist1";
            default: return "mnist6";
        endcase
    endfunction

    function string convert2string();
        string s;
        s = $sformatf("pkg_size=%0d spacing=%0d gaps=%s(%0d%%, max %0d) tlast=%s ready=",
                      pkg_size, spacing, gap_style.name(), gap_pct, max_gap, tlast.name());
        for (int k = 0; k < n_cores; k++) begin
            s = {s, (k ? "/" : ""), rdy[k].name()};
            if (rdy[k] != G4K_RDY_HIGH) s = {s, $sformatf("(%0d%s)", rdy_len[k], rdy[k] == G4K_RDY_RAND ? $sformatf(",%0d%%", rdy_pct[k]) : "")};
        end
        if (rst != G4K_RST_NONE) s = {s, $sformatf(" reset=%s(at %0d%%, len %0d)", rst.name(), rst_frac, rst_len)};
        s = {s, " images="};
        for (int i = 0; i < pkg_size; i++) begin
            s = {s, (i ? "," : "")};
            case (img_kind[i])
                G4K_IMG_MNIST : s = {s, mnist_name(i)};
                G4K_IMG_GEN   : s = {s, img_type[i].name()};
                default       : s = {s, img_type[i].name(), "+bias"};
            endcase
        end
        return s;
    endfunction
endclass : g9_g4_knobs


class g9_g4_cr_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_cr_test)

    int unsigned n_pkgs = 25;
    bit          rst_off, stall_off;
    bit          rdy_busy [MAX_CORES];
    // what was picked, for the report
    int unsigned n_size [string];
    int unsigned n_rst  [g4k_rst_e];
    int unsigned n_rdy  [g4k_rdy_e];
    int unsigned n_gap  [g4k_gap_e];
    int unsigned n_tl   [tlast_mode_e];
    int unsigned n_imgs, n_resets_done, n_resets_missed;

    function new (string name, uvm_component parent);
        super.new(name, parent);
        drain_timeout_cycles = 400000;
        idle_timeout_cycles  = 400000;
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        void'($value$plusargs("G4_PKGS=%d", n_pkgs));
        rst_off   = $test$plusargs("G4_RST_OFF");
        stall_off = $test$plusargs("G4_STALL_OFF");
    endfunction

    // Replace about 25% of the pixels by a corner value
    function void bias_pixels(ref image_t px);
        byte unsigned corner [5] = '{8'd0, 8'd127, 8'd128, 8'd129, 8'd255};
        for (int p = 0; p < IMG_PIXELS; p++)
            if ($urandom_range(99) < 25) px[p] = corner[$urandom_range(4)];
    endfunction

    function void make_images(g9_g4_knobs k, ref image_t imgs [$]);
        imgs.delete();
        for (int i = 0; i < k.pkg_size; i++) begin
            image_t px;
            case (k.img_kind[i])
                G4K_IMG_MNIST : px = sample(k.mnist_name(i));
                G4K_IMG_GEN   : px = make_image(k.img_type[i]);
                default       : begin px = make_image(k.img_type[i]); bias_pixels(px); end
            endcase
            imgs.push_back(px);
        end
    endfunction

    // One ready pattern per core at a time; a new one only once the last ended
    task start_ready(g9_g4_knobs k);
        for (int c = 0; c < m_cfg.num_cores; c++) begin
            automatic int kk = c;
            ready_seq     rs;
            if (k.rdy[kk] == G4K_RDY_HIGH || rdy_busy[kk]) continue;
            rs = ready_seq::type_id::create($sformatf("cr_rdy%0d", kk));
            rs.mode    = (k.rdy[kk] == G4K_RDY_LOW) ? READY_LOW : READY_RANDOM;
            rs.cycles  = k.rdy_len[kk];
            rs.low_pct = k.rdy_pct[kk];
            rdy_busy[kk] = 1;
            fork
                begin
                    rs.start(m_env.m_result_agent[kk].m_sqr);
                    rdy_busy[kk] = 0;
                end
            join_none
        end
    endtask

    // Pixel count (over all cores) at which the reset goes off
    function int unsigned reset_point(g9_g4_knobs k);
        int unsigned total = k.pkg_size * IMG_PIXELS;
        int unsigned p     = (total * k.rst_frac) / 100;
        case (k.rst)
            G4K_RST_MID_BEAT : begin if (p % 4 == 0) p += 1 + $urandom_range(2); end
            G4K_RST_BOUNDARY : p = IMG_PIXELS * (1 + (k.rst_frac % (k.pkg_size - 1)));
            G4K_RST_STALL    : p = total - 1;    // waits for the stall itself, see below
            default          : ;
        endcase
        if (p == 0) p = 1;
        if (p >= total) p = total - 1;
        return p;
    endfunction

    function int unsigned px_now();
        int unsigned s = 0;
        for (int c = 0; c < m_cfg.num_cores; c++) s += m_g4env.m_router.n_px_core[c];
        return s;
    endfunction

    // Router blocked by a core: offering a beat, tready low, for 'n' cycles
    task wait_router_stalled(int unsigned n, ref bit sent, output bit seen);
        virtual dma_if d = m_g4cfg.dma_vif;
        int unsigned   run = 0;
        seen = 0;
        while (!sent) begin
            @(d.mon_cb);
            if (d.mon_cb.busy === 1'b1 && d.mon_cb.tvalid === 1'b1 && d.mon_cb.tready !== 1'b1) run++;
            else run = 0;
            if (run >= n) begin
                seen = 1;
                return;
            end
        end
    endtask

    task send_with_reset(g9_g4_knobs k, image_t imgs [$]);
        bit          to, sent = 0, hit = 0;
        int unsigned base = px_now();
        int unsigned at   = reset_point(k);
        fork
            begin
                send_package(imgs, "cr", -1, k.gap_pct, k.max_gap, k.tlast, -1, 0, to);
                sent = 1;
            end
            begin
                if (k.rst == G4K_RST_STALL) wait_router_stalled(200, sent, hit);
                else begin
                    while (px_now() - base < at && !sent) @(m_cfg.clk_rst_vif.mon_cb);
                    hit = !sent;
                end
                if (hit) begin
                    `uvm_info("CR", $sformatf("reset %s now: %0d of %0d pixels of this package delivered",
                                              k.rst.name(), px_now() - base, k.pkg_size * IMG_PIXELS), UVM_LOW)
                    do_reset(0, k.rst_len);
                    n_resets_done++;
                end
            end
        join
        if (hit) check_after_reset();
        else begin
            `uvm_info("CR", $sformatf("reset %s not reached: the package ended first", k.rst.name()), UVM_LOW)
            n_resets_missed++;
        end
    endtask

    virtual task run_traffic();
        g9_g4_knobs k = g9_g4_knobs::type_id::create("k");
        image_t     imgs [$];
        bit         to;
        k.n_cores = m_cfg.num_cores;
        `uvm_info(get_name(), $sformatf("Grade 4 random test: %0d packages, %0d cores%s%s (seed: see the first line of run.log)",
                                        n_pkgs, m_cfg.num_cores, rst_off ? ", no resets" : "",
                                        stall_off ? ", ready always high" : ""), UVM_LOW)
        for (int p = 1; p <= n_pkgs; p++) begin
            if (!k.randomize() with {
                if (local::rst_off) rst == G4K_RST_NONE;
                if (local::stall_off) foreach (rdy[c]) rdy[c] == G4K_RDY_HIGH;
            }) `uvm_fatal(get_name(), "Failed to randomize the grade 4 knobs")
            `uvm_info("CR", $sformatf("package %0d/%0d: %s", p, n_pkgs, k.convert2string()), UVM_LOW)
            n_size[k.pkg_size <= 3 ? $sformatf("%0d", k.pkg_size) : (k.pkg_size <= 5 ? "4-5" : "6-20")]++;
            n_rst[k.rst]++;
            n_gap[k.gap_style]++;
            n_tl[k.tlast]++;
            for (int c = 0; c < m_cfg.num_cores; c++) n_rdy[k.rdy[c]]++;
            n_imgs += k.pkg_size;

            // K6: spacing; 0 = straight after the last beat of the previous package
            cycles(k.spacing);
            // K7 idle reset: between packages, router idle
            if (k.rst == G4K_RST_IDLE) begin
                wait_router_idle();
                `uvm_info("CR", "reset RST_IDLE now: router idle", UVM_LOW)
                do_reset(0, k.rst_len);
                check_after_reset();
                n_resets_done++;
            end
            make_images(k, imgs);
            start_ready(k);
            if (k.rst inside {G4K_RST_MID_BEAT, G4K_RST_BOUNDARY, G4K_RST_MID_PKG, G4K_RST_STALL})
                send_with_reset(k, imgs);
            else
                send_package(imgs, "cr", -1, k.gap_pct, k.max_gap, k.tlast, -1, 0, to);
        end
        wait_router_idle();
    endtask

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        $display("================ g9_g4_cr_test (grade 4 random) ================");
        $display("  packages %0d, images %0d, cores %0d", n_pkgs, n_imgs, m_cfg.num_cores);
        foreach (n_size[s]) $display("  pkg_size %-5s : %0d packages", s, n_size[s]);
        foreach (n_gap[g])  $display("  DMA gaps %-14s : %0d packages", g.name(), n_gap[g]);
        foreach (n_tl[t])   $display("  tlast %-13s : %0d packages", t.name(), n_tl[t]);
        foreach (n_rdy[r])  $display("  ready %-13s : %0d core-packages", r.name(), n_rdy[r]);
        foreach (n_rst[r])  $display("  reset %-17s : %0d packages", r.name(), n_rst[r]);
        $display("  resets done %0d, not reached (package ended first) %0d", n_resets_done, n_resets_missed);
        $display("=================================================================");
    endfunction
endclass : g9_g4_cr_test
