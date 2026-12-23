//------------------------------------------------------------------------------
// Grade 4 directed tests, steps 1 and 2 of the grade 4 plan.
// Run with  do run_g4.do <test_name>
// Each test only sets up the situation; the router model (layer 1), the
// per-core score check (layer 2), the package check (layer 3) and the
// assertions judge it.
//------------------------------------------------------------------------------

//------------------------------------------------------------------------------
// g9_g4_smoke_test (F-IR-01, 02, 03, 06): pkg_size 1, MNIST sample 6. The image
// must reach core 0 only and give the golden scores (-35 10 4 3 84 19 -18 9
// 41 39, class 4). The router hands the core one byte per cycle, so the core
// latency should be Group 7's 391 cycles.
//------------------------------------------------------------------------------
class g9_g4_smoke_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_smoke_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        image_t imgs [$];
        imgs.push_back(sample("mnist6"));
        send_pkg(imgs, "smoke");
        wait_router_idle();
        wait_for_drain();
        // Grade 3 measured 391 cycles = 392 clock edges from the last pixel
        // handshake (how the monitors count). Either reading is Group 7's number.
        if (!(m_env.m_scoreboard.last_latency inside {391, 392}))
            `uvm_warning(get_name(), $sformatf("Core 0 latency %0d cycles, Group 7 quote 391 (392 counted in edges)", m_env.m_scoreboard.last_latency))
        else
            `uvm_info(get_name(), $sformatf("Core 0 latency %0d: matches Group 7's 391 cycles (392 counted in edges)",
                                            m_env.m_scoreboard.last_latency), UVM_LOW)
        for (int k = 1; k < m_cfg.num_cores; k++)
            if (m_g4env.m_router.n_px_core[k] != 0)
                `uvm_error(get_name(), $sformatf("Core %0d received %0d pixels in a 1-image package", k, m_g4env.m_router.n_px_core[k]))
    endtask
endclass : g9_g4_smoke_test

//------------------------------------------------------------------------------
// g9_g4_byte_order_test (F-IR-02, 03): images whose pixel value encodes its
// position, so a swapped, shifted, dropped or repeated byte shows up at the
// exact pixel in the router model.
//   image A: pixel p = p mod 256            (00 01 02 03 ... in each beat)
//   image B: pixel p = 255 - (p mod 256)    (so core 1 gets a different image)
//   image C: pixel p = (p / 4) mod 256 in byte 0 of a beat, 0x0F/0xF0/0xAA in
//            bytes 1..3 (checks which byte lane each pixel comes from)
// pkg_size 1 (A), then pkg_size 3 (A, B, C): A and C to core 0, B to core 1.
//------------------------------------------------------------------------------
class g9_g4_byte_order_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_byte_order_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        image_t a, b, c;
        image_t imgs [$];
        bit [7:0] lane [4] = '{8'h00, 8'h0F, 8'hF0, 8'hAA};
        for (int p = 0; p < IMG_PIXELS; p++) begin
            a[p] = p % 256;
            b[p] = 255 - (p % 256);
            c[p] = (p % 4 == 0) ? 8'((p / 4) % 256) : lane[p % 4];
        end
        imgs.push_back(a);
        send_pkg(imgs, "byte order: A");
        wait_router_idle();
        imgs.delete();
        imgs.push_back(a);
        imgs.push_back(b);
        imgs.push_back(c);
        send_pkg(imgs, "byte order: A B C");
    endtask
endclass : g9_g4_byte_order_test

//------------------------------------------------------------------------------
// g9_g4_round_robin_test (F-IR-07, 13, 15): pkg_size 2, 3 and 5, each after
// the router went idle. Images alternate core 0, 1, 0, ... (with 2 cores);
// every package starts again at core 0. Core 1 gets its image while core 0
// is still computing (parallel operation). All images are different, so a
// misrouted image is a pixel mismatch, not only a wrong count.
//------------------------------------------------------------------------------
class g9_g4_round_robin_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_round_robin_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        image_t     pool [$];
        image_t     imgs [$];
        img_type_e  types [6] = '{IMG_RANDOM, IMG_SPARSE, IMG_CHECKER, IMG_STRIPES, IMG_IMPULSE, IMG_FULL};
        int unsigned sizes [3] = '{2, 3, 5};

        pool.push_back(sample("mnist0"));
        pool.push_back(sample("mnist6"));
        pool.push_back(sample("mnist1"));
        foreach (types[i]) pool.push_back(make_image(types[i]));
        while (pool.size() < 10) pool.push_back(make_image(IMG_RANDOM));

        foreach (sizes[s]) begin
            imgs.delete();
            for (int i = 0; i < sizes[s]; i++) imgs.push_back(pool[(i + 3 * s) % pool.size()]);
            `uvm_info(get_name(), $sformatf("Package of %0d images: expect cores %s", sizes[s], core_list(sizes[s])), UVM_LOW)
            send_pkg(imgs, $sformatf("round robin %0d", sizes[s]));
            wait_router_idle();
        end
    endtask

    function string core_list(int unsigned n);
        string r = "";
        for (int i = 0; i < n; i++) r = {r, $sformatf("%0d ", i % m_cfg.num_cores)};
        return r;
    endfunction
endclass : g9_g4_round_robin_test

//------------------------------------------------------------------------------
// g9_g4_packages_test (F-IR-08, 11, 14): packages back to back, sizes 1, 2, 3,
// 3, 1, with no idle cycle between them on the DMA side. The router takes the
// next package's first beat while it sends the last byte of the current one,
// and latches the next pkg_size one cycle later; image 0 of every package must
// still go to core 0. This is the case the router model's beat counting is for.
//------------------------------------------------------------------------------
class g9_g4_packages_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_packages_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        int unsigned sizes [5] = '{1, 2, 3, 3, 1};
        image_t      imgs [$];
        int unsigned n = 0;
        foreach (sizes[s]) begin
            imgs.delete();
            for (int i = 0; i < sizes[s]; i++) begin
                imgs.push_back((n % 3 == 0) ? sample("mnist0") : make_image(IMG_RANDOM));
                n++;
            end
            send_pkg(imgs, $sformatf("back to back %0d of %0d (size %0d)", s + 1, $size(sizes), sizes[s]));
        end
    endtask
endclass : g9_g4_packages_test

//------------------------------------------------------------------------------
// g9_g4_core_stall_test (F-IR-05, 16): one stalled core stops the whole input.
//
// Core 1's fc_out_ready is held low from the start for STALL_CYCLES, while one
// package of PKG_SIZE (6) different images is sent. Images 1, 3, 5 go to core 1.
// Core 1 cannot hand out its results, so it fills up: at FLATTEN_FIFO_DEPTH 512
// a blocked core still takes 2 images + 455 pixels (2023 pixels, measured 19 Dec)
// before its input stops. So the router should stall partway through image 5,
// core 1's third image, after core 0 has received all of images 0, 2 and 4.
//
// Checks
//   - the router really stalls: s_axis_tready stays low (with tvalid high and
//     busy high) for at least MIN_STALL cycles; the longest such run is logged
//   - at the moment it stalls, core 1 is inside its third image (between 2 and
//     3 images of pixels) and core 0 has exactly its 3 images (2352 pixels)
//   - while stalled, core 0 gets no pixels: the router does not skip image 5
//     to the free core (the router model would also report that pixel by pixel)
//   - after the stall ends, every image completes, routed and scored correctly
//------------------------------------------------------------------------------
class g9_g4_core_stall_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_core_stall_test)

    int unsigned PKG_SIZE     = 6;
    int unsigned STALL_CYCLES = 20000;
    int unsigned MIN_STALL    = 1000;
    int unsigned DETECT       = 100;   // tready low this long = router stalled (normal gaps are 3 cycles)

    // what the stall watcher saw
    bit          stalled;
    int unsigned stall_cycle, longest_low;
    int unsigned px_at_stall [MAX_CORES];
    int unsigned px_core0_before, px_core0_after;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        image_t imgs [$];
        bit     done = 0;
        imgs.push_back(sample("mnist0"));
        imgs.push_back(sample("mnist6"));
        imgs.push_back(sample("mnist1"));
        imgs.push_back(make_image(IMG_RANDOM));
        imgs.push_back(make_image(IMG_SPARSE));
        imgs.push_back(make_image(IMG_CHECKER));
        while (imgs.size() < PKG_SIZE) imgs.push_back(make_image(IMG_RANDOM));

        if (m_cfg.num_cores != 2)
            `uvm_warning(get_name(), $sformatf("Written for 2 cores; with %0d cores the expected stall point differs", m_cfg.num_cores))

        `uvm_info(get_name(), $sformatf("Core 1 fc_out_ready low for %0d cycles; package of %0d images", STALL_CYCLES, PKG_SIZE), UVM_LOW)
        void'(set_core_ready(1, READY_LOW, STALL_CYCLES));
        fork
            begin
                send_pkg(imgs, "core stall");
                done = 1;
            end
            watch_stall(done);
        join
        wait_router_idle();
        report_stall();
    endtask

    // Cycle by cycle: tready low while the router is busy and the DMA offers a beat
    task watch_stall(ref bit done);
        virtual dma_if d = m_g4cfg.dma_vif;
        int unsigned   run = 0, cyc = 0;
        while (!done) begin
            @(d.mon_cb);
            cyc++;
            if (d.mon_cb.busy === 1'b1 && d.mon_cb.tvalid === 1'b1 && d.mon_cb.tready !== 1'b1) begin
                run++;
                if (run == DETECT && !stalled) begin
                    stalled     = 1;
                    stall_cycle = cyc - DETECT;
                    for (int k = 0; k < m_cfg.num_cores; k++) px_at_stall[k] = m_g4env.m_router.n_px_core[k];
                    px_core0_before = m_g4env.m_router.n_px_core[0];
                    `uvm_info(get_name(), $sformatf("Router stalled at cycle %0d of the package: s_axis_tready low for %0d cycles. Pixels so far: core 0 %0d, core 1 %0d",
                                                    stall_cycle, DETECT, px_at_stall[0], px_at_stall[1]), UVM_LOW)
                end
            end else begin
                if (run > longest_low) longest_low = run;
                if (stalled && run >= DETECT && px_core0_after == 0) px_core0_after = m_g4env.m_router.n_px_core[0];
                run = 0;
            end
        end
        if (run > longest_low) longest_low = run;
    endtask

    function void report_stall();
        int unsigned lo = 2 * IMG_PIXELS, hi = 3 * IMG_PIXELS;
        if (!stalled) begin
            `uvm_error(get_name(), $sformatf("The router never stalled (longest s_axis_tready-low run %0d cycles). Core 1 should have filled up during image 5",
                                             longest_low))
            return;
        end
        `uvm_info(get_name(), $sformatf("Longest stall: s_axis_tready low for %0d cycles (core 1 blocked for %0d)", longest_low, STALL_CYCLES), UVM_LOW)
        if (longest_low < MIN_STALL)
            `uvm_error(get_name(), $sformatf("Router stall only %0d cycles, expected at least %0d", longest_low, MIN_STALL))
        if (m_cfg.num_cores == 2) begin
            if (px_at_stall[1] <= lo || px_at_stall[1] >= hi)
                `uvm_error(get_name(), $sformatf("Router stalled with core 1 at pixel %0d; expected inside its third image (%0d to %0d)",
                                                 px_at_stall[1], lo, hi))
            else
                `uvm_info(get_name(), $sformatf("Stall point OK: core 1 had taken %0d pixels = 2 images + %0d (19 Dec measurement: 2 images + 455)",
                                                px_at_stall[1], px_at_stall[1] - lo), UVM_LOW)
            if (px_at_stall[0] != 3 * IMG_PIXELS)
                `uvm_error(get_name(), $sformatf("At the stall core 0 had %0d pixels, expected exactly its 3 images (%0d)", px_at_stall[0], 3 * IMG_PIXELS))
            // no skipping: core 0 got nothing while the router was stalled
            if (px_core0_after != 0 && px_core0_after != px_core0_before)
                `uvm_error(get_name(), $sformatf("Core 0 received %0d pixels while the router was stalled on core 1 (skipped ahead?)",
                                                 px_core0_after - px_core0_before))
            else
                `uvm_info(get_name(), "No skipping: core 0 received nothing while the router waited for core 1", UVM_LOW)
        end
    endfunction
endclass : g9_g4_core_stall_test

//------------------------------------------------------------------------------
// g9_g4_reset_test (F-IR-21): reset in three router situations, each followed
// by a normal package of 2 images.
//   1. mid-beat        core 0 has taken 101 pixels: the router is on byte 1 of
//                      beat 25 (3 bytes of that beat still in data_reg)
//   2. image boundary  core 0 has taken all 784 pixels of image 0: the router
//                      has just switched target_accel to core 1
//   3. mid-package     5-image package, core 0 is halfway through image 2
//                      (784 + 400 pixels) while core 1 holds image 1 and
//                      core 0 is still computing image 0
// The reset comes from the reset agent, so the scoreboard and the router model
// see it: the cut package is closed without a split check, pending results
// are dropped.
// Checks after every reset
//   - router idle (busy low, s_axis_tready low), every core ready again
//   - the next package starts on core 0 (round-robin pointer reset): the
//     router model reports any pixel that lands on core 1 first
//   - no stray pixel on any core between the reset and the next package
//   - the next package's results are exact (cores recovered)
//   4. result waiting  core 0 holds a finished result it cannot hand out
//                      (fc_out_ready low) when the reset comes
// At the end: 3 packages cut by reset, 5 complete and correct.
//------------------------------------------------------------------------------
class g9_g4_reset_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_reset_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        image_t pool [$];
        pool.push_back(sample("mnist0"));
        pool.push_back(sample("mnist6"));
        pool.push_back(sample("mnist1"));
        pool.push_back(make_image(IMG_RANDOM));
        pool.push_back(make_image(IMG_SPARSE));

        reset_case("mid-beat",       2, 0, 101,              pool);
        reset_case("image boundary", 2, 0, IMG_PIXELS,       pool);
        reset_case("mid-package",    5, 0, IMG_PIXELS + 400, pool);
        reset_result_waiting(pool);

        if (m_g4env.m_router.n_pkg_cut != 3)
            `uvm_error(get_name(), $sformatf("Router model closed %0d packages at a reset, expected 3", m_g4env.m_router.n_pkg_cut))
        // 3 clean packages after the cut ones, plus the 1-image package and its
        // clean package in the result-waiting case
        if (m_g4env.m_router.n_pkg_ok != 5)
            `uvm_error(get_name(), $sformatf("%0d packages completed correctly, expected 5", m_g4env.m_router.n_pkg_ok))
    endtask

    // Case 4, reset while a result waits (grade 3 cg_reset bin RST_RESULT_WAITING,
    // F-X-01): core 0's fc_out_ready is held low, one image goes in completely,
    // core 0 offers its result and cannot hand it out; reset 20 cycles later.
    // The result must be thrown away (never handed out after the reset), the
    // router must be idle, and the next package must be exact.
    task reset_result_waiting(image_t pool [$]);
        image_t      imgs [$];
        int unsigned n = 0;
        `uvm_info(get_name(), "Reset case 'result waiting': core 0 fc_out_ready low, 1-image package", UVM_LOW)
        void'(set_core_ready(0, READY_LOW, 4000));   // one image takes ~1430 cycles to stream + 392 to compute
        imgs.push_back(pool[2]);
        send_pkg(imgs, "result waiting");
        while (m_cfg.result_vif[0].mon_cb.valid !== 1'b1 && n < 3000) begin
            @(m_cfg.clk_rst_vif.mon_cb);
            n++;
        end
        if (m_cfg.result_vif[0].mon_cb.valid !== 1'b1)
            `uvm_error(get_name(), "Reset case 'result waiting': core 0 never offered its result")
        cycles(20);
        if (m_cfg.result_vif[0].mon_cb.valid !== 1'b1 || m_cfg.result_vif[0].mon_cb.ready !== 1'b0)
            `uvm_error(get_name(), "Reset case 'result waiting': result is not waiting (valid high, ready low) at the reset")
        `uvm_info(get_name(), "Reset case 'result waiting': reset now, with core 0's result waiting", UVM_LOW)
        do_reset(0, 5);
        check_after_reset();

        imgs.delete();
        imgs.push_back(pool[3]);
        imgs.push_back(pool[4]);
        send_pkg(imgs, "after reset (result waiting)");
        wait_router_idle();
        wait_for_drain();
        `uvm_info(get_name(), "Reset case 'result waiting' done", UVM_LOW)
    endtask

    // Send a package of 'size' images and reset once core 'core' has taken
    // 'at_px' pixels of it; then check the router and send a clean package.
    task reset_case(string what, int unsigned size, int unsigned core, int unsigned at_px, image_t pool [$]);
        image_t      imgs [$];
        int unsigned base [MAX_CORES];
        int unsigned after_rst [MAX_CORES];
        bit          sent = 0;

        for (int i = 0; i < size; i++) imgs.push_back(pool[i % pool.size()]);
        foreach (base[k]) base[k] = m_g4env.m_router.n_px_core[k];
        `uvm_info(get_name(), $sformatf("Reset case '%s': package of %0d, reset when core %0d has taken %0d pixels",
                                        what, size, core, at_px), UVM_LOW)
        fork
            begin
                send_pkg(imgs, $sformatf("to be cut (%s)", what));
                sent = 1;
            end
            begin
                while (m_g4env.m_router.n_px_core[core] - base[core] < at_px && !sent)
                    @(m_cfg.clk_rst_vif.mon_cb);
                if (sent)
                    `uvm_error(get_name(), $sformatf("Reset case '%s': package finished before the reset point", what))
                else begin
                    `uvm_info(get_name(), $sformatf("Reset case '%s': reset now (core 0 %0d pixels, core 1 %0d pixels of this package)", what,
                                                    m_g4env.m_router.n_px_core[0] - base[0],
                                                    m_g4env.m_router.n_px_core[1] - base[1]), UVM_LOW)
                    do_reset(0, 5);
                end
            end
        join

        // Router idle, cores ready, and nothing moves on any link for a while
        check_after_reset();
        foreach (after_rst[k]) after_rst[k] = m_g4env.m_router.n_px_core[k];
        cycles(50);
        for (int k = 0; k < m_cfg.num_cores; k++)
            if (m_g4env.m_router.n_px_core[k] != after_rst[k])
                `uvm_error(get_name(), $sformatf("Reset case '%s': core %0d got %0d stray pixels after the reset",
                                                 what, k, m_g4env.m_router.n_px_core[k] - after_rst[k]))

        // A clean package: must start on core 0, results exact
        imgs.delete();
        imgs.push_back(pool[3]);
        imgs.push_back(pool[4]);
        send_pkg(imgs, $sformatf("after reset (%s)", what));
        wait_router_idle();
        wait_for_drain();
        `uvm_info(get_name(), $sformatf("Reset case '%s' done", what), UVM_LOW)
    endtask
endclass : g9_g4_reset_test

//------------------------------------------------------------------------------
// Plan step 3, the four DMA-side tests. Each starts watch_dma() in the
// background (busy edges, gaps, bytes per busy period, see the base test).
//------------------------------------------------------------------------------

//------------------------------------------------------------------------------
// g9_g4_dma_gaps_test (F-IR-04): random idle cycles (tvalid low) between DMA
// beats. The router must hold its place: no byte lost, repeated or sent to
// the wrong core, and busy stays high through every gap.
//   package 1  size 2, gap before 20% of beats, 1..4 cycles
//   package 2  size 3, 50% of beats, 1..20 cycles
//   package 3  size 2, a gap before every beat, 1 cycle (the slowest DMA)
//   package 4  size 2, 5% of beats, 1..50 cycles (long gaps)
//   package 5+6  sizes 2 and 1 back to back, 30% of beats, 1..8 cycles
// Checks: router model and scores; 6 packages OK; 6 busy periods (gaps never
// drop busy); gap cycles were really seen.
//------------------------------------------------------------------------------
class g9_g4_dma_gaps_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_dma_gaps_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        int unsigned sizes [6] = '{2, 3, 2, 2, 2, 1};
        int unsigned pct   [6] = '{20, 50, 100, 5, 30, 30};
        int unsigned mx    [6] = '{4, 20, 1, 50, 8, 8};
        image_t      pool [$];
        image_t      imgs [$];
        int unsigned n = 0;
        bit          to;

        pool.push_back(sample("mnist0"));
        pool.push_back(sample("mnist6"));
        pool.push_back(sample("mnist1"));
        pool.push_back(make_image(IMG_RANDOM));
        pool.push_back(make_image(IMG_STRIPES));
        pool.push_back(make_image(IMG_CHECKER));

        fork watch_dma(); join_none
        foreach (sizes[s]) begin
            imgs.delete();
            for (int i = 0; i < sizes[s]; i++) imgs.push_back(pool[n++ % pool.size()]);
            send_package(imgs, $sformatf("gaps %0d%% up to %0d cycles", pct[s], mx[s]), -1, pct[s], mx[s],
                         TLAST_LAST, -1, 0, to);
            // packages 5 and 6 go back to back, the others after the router is idle
            if (s != 4) wait_router_idle();
        end
        wait_for_drain();
        w_stop = 1;

        `uvm_info(get_name(), $sformatf("DMA gaps seen: %0d cycles with busy high and tvalid low", w_gap_cyc), UVM_LOW)
        if (w_gap_cyc == 0)
            `uvm_error(get_name(), "No DMA gap was seen while the router was busy")
        if (m_g4env.m_router.n_pkg_ok != 6)
            `uvm_error(get_name(), $sformatf("%0d packages completed correctly, expected 6", m_g4env.m_router.n_pkg_ok))
        if (w_fall != 6)
            `uvm_error(get_name(), $sformatf("busy fell %0d times for 6 packages: a gap must not end a package", w_fall))
    endtask
endclass : g9_g4_dma_gaps_test

//------------------------------------------------------------------------------
// g9_g4_tlast_test (F-IR-09): the router ignores tlast and ends a package by
// counting beats (196 x pkg_size). tlast comes one beat early, on a random
// beat, never, and on the last beat (packages of 3, after idle), then early
// and never on two packages of 2 sent back to back.
// Checks: 6 packages OK with the normal split; busy falls once per package
// and only after all of its bytes (bytes per busy period = 784 x pkg_size).
// A late tlast cannot be made: the driver never sends extra beats.
//------------------------------------------------------------------------------
class g9_g4_tlast_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_tlast_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        tlast_mode_e modes [6] = '{TLAST_EARLY, TLAST_RANDOM, TLAST_NONE, TLAST_LAST, TLAST_EARLY, TLAST_NONE};
        int unsigned sizes [6] = '{3, 3, 3, 3, 2, 2};
        image_t      pool [$];
        image_t      imgs [$];
        int unsigned n = 0;
        bit          to;

        pool.push_back(sample("mnist6"));
        pool.push_back(sample("mnist0"));
        pool.push_back(sample("mnist1"));
        pool.push_back(make_image(IMG_RANDOM));
        pool.push_back(make_image(IMG_SPARSE));

        fork watch_dma(); join_none
        foreach (modes[s]) begin
            imgs.delete();
            for (int i = 0; i < sizes[s]; i++) imgs.push_back(pool[n++ % pool.size()]);
            send_package(imgs, $sformatf("tlast %s", modes[s].name()), -1, 0, 4, modes[s], -1, 0, to);
            if (s != 4) wait_router_idle();
        end
        wait_for_drain();
        w_stop = 1;

        if (m_g4env.m_router.n_pkg_ok != 6)
            `uvm_error(get_name(), $sformatf("%0d packages completed correctly, expected 6", m_g4env.m_router.n_pkg_ok))
        if (w_fall != 6)
            `uvm_error(get_name(), $sformatf("busy fell %0d times for 6 packages", w_fall))
        foreach (w_period_px[i])
            if (i < 6 && w_period_px[i] != sizes[i] * IMG_PIXELS)
                `uvm_error(get_name(), $sformatf("Package %0d (tlast %s): busy period carried %0d bytes, expected %0d",
                                                 i + 1, modes[i].name(), w_period_px[i], sizes[i] * IMG_PIXELS))
            else if (i < 6)
                `uvm_info(get_name(), $sformatf("Package %0d (tlast %s): busy fell after all %0d bytes",
                                                i + 1, modes[i].name(), w_period_px[i]), UVM_LOW)
    endtask
endclass : g9_g4_tlast_test

//------------------------------------------------------------------------------
// g9_g4_busy_test (F-IR-19): when busy is high.
//   1. 50 idle cycles after reset: busy stays low
//   2. package of 1 (after idle)
//   3. package of 3 with DMA gaps up to 30 cycles: busy stays high through them
//   4. packages of 2 and 2 back to back
// Checks (the watcher checks every rise against the RTL's start condition)
//   - 4 rises and 4 falls; bytes per busy period 784, 2352, 1568, 1568
//   - busy falls 1 cycle after the last byte goes to a core
//   - between the back-to-back packages busy is low for exactly 1 cycle
//   - reported, not an error: how many images the cores were still computing
//     when busy fell. busy does not cover compute time: question for Group 7
//------------------------------------------------------------------------------
class g9_g4_busy_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_busy_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        int unsigned exp_px [4] = '{1 * IMG_PIXELS, 3 * IMG_PIXELS, 2 * IMG_PIXELS, 2 * IMG_PIXELS};
        image_t      imgs [$];
        bit          to;

        fork watch_dma(); join_none
        cycles(50);
        if (w_rise != 0)
            `uvm_error(get_name(), "busy rose with no DMA traffic")
        else
            `uvm_info(get_name(), "50 idle cycles: busy stayed low", UVM_LOW)

        imgs.push_back(sample("mnist6"));
        send_pkg(imgs, "busy: 1 image");
        wait_router_idle();

        imgs.delete();
        imgs.push_back(sample("mnist0"));
        imgs.push_back(sample("mnist1"));
        imgs.push_back(make_image(IMG_RANDOM));
        send_package(imgs, "busy: 3 images with gaps", -1, 10, 30, TLAST_LAST, -1, 0, to);
        wait_router_idle();

        imgs.delete();
        imgs.push_back(make_image(IMG_CHECKER));
        imgs.push_back(sample("mnist6"));
        send_pkg(imgs, "busy: back to back A");
        send_pkg(imgs, "busy: back to back B");
        wait_router_idle();
        wait_for_drain();
        w_stop = 1;

        if (w_rise != 4 || w_fall != 4)
            `uvm_error(get_name(), $sformatf("busy rose %0d and fell %0d times, expected 4 and 4", w_rise, w_fall))
        foreach (w_period_px[i]) begin
            if (i >= 4) break;
            if (w_period_px[i] != exp_px[i])
                `uvm_error(get_name(), $sformatf("Busy period %0d carried %0d bytes, expected %0d", i + 1, w_period_px[i], exp_px[i]))
            if (w_fall_lag[i] != 1)
                `uvm_error(get_name(), $sformatf("Busy period %0d: busy fell %0d cycles after the last byte, expected 1", i + 1, w_fall_lag[i]))
            `uvm_info(get_name(), $sformatf("Busy period %0d: %0d bytes, busy fell %0d cycle after the last byte, %0d image(s) still computing in the cores",
                                            i + 1, w_period_px[i], w_fall_lag[i], w_pending[i]), UVM_LOW)
        end
        // w_low[k] is the low time before rise k+2; the back-to-back pair is rise 4
        if (w_low.size() < 3)
            `uvm_error(get_name(), $sformatf("Only %0d busy-low periods between packages recorded", w_low.size()))
        else if (w_low[2] != 1)
            `uvm_error(get_name(), $sformatf("Between back-to-back packages busy was low %0d cycles, expected 1", w_low[2]))
        else
            `uvm_info(get_name(), "Between back-to-back packages busy was low for exactly 1 cycle", UVM_LOW)
        if (w_gap_cyc == 0)
            `uvm_error(get_name(), "Package 3 had no DMA gap while busy")
        else
            `uvm_info(get_name(), $sformatf("busy stayed high through %0d gap cycles", w_gap_cyc), UVM_LOW)
        foreach (w_pending[i])
            if (i < 4 && w_pending[i] > 0) begin
                `uvm_info(get_name(), "Note for Group 7: busy falls while the cores are still computing (busy = router busy, not system busy)", UVM_LOW)
                break;
            end
    endtask
endclass : g9_g4_busy_test

//------------------------------------------------------------------------------
// g9_g4_short_package_test (F-IR-22): fewer beats than pkg_size says. The
// router does not time out: it keeps waiting for the missing beats, and only
// a reset clears it. (Group 7's rule is that software never does this.)
//   case 1  pkg_size 2, 296 beats (image 0 and 400 pixels of image 1). Core 0
//           finishes image 0; for 2000 cycles busy and s_axis_tready stay
//           high and nothing moves; core 1 holds exactly 400 pixels. Reset,
//           then a clean package of 2.
//   case 2  pkg_size 2, only image 0 (196 beats). The router waits; then a
//           new 1-image package is sent. The router takes it as image 1 of
//           the open package, so it goes to core 1, not core 0. Reported as
//           a finding (expected from the RTL, not an error). Then a clean
//           package of 2 starts on core 0.
// At the end: 1 package cut by reset, 3 OK.
//------------------------------------------------------------------------------
class g9_g4_short_package_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_short_package_test)

    int unsigned HOLD = 2000;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        image_t      a, b, c, d;
        image_t      imgs [$];
        int unsigned base [MAX_CORES];
        bit          to;

        a = sample("mnist0");
        b = sample("mnist6");
        c = sample("mnist1");
        d = make_image(IMG_RANDOM);

        // case 1
        foreach (base[k]) base[k] = m_g4env.m_router.n_px_core[k];
        imgs.push_back(a);
        imgs.push_back(b);
        send_package(imgs, "short: pkg_size 2, 296 beats", -1, 0, 4, TLAST_LAST, 196 + 100, 0, to);
        wait_delivered();
        wait_for_drain();
        hold_check("case 1", HOLD);
        if (m_g4env.m_router.n_px_core[1] - base[1] != 400)
            `uvm_error(get_name(), $sformatf("Case 1: core 1 holds %0d pixels of image 1, expected 400", m_g4env.m_router.n_px_core[1] - base[1]))
        `uvm_info(get_name(), "Case 1: reset to clear the short package", UVM_LOW)
        do_reset(0, 5);
        check_after_reset();
        imgs.delete();
        imgs.push_back(c);
        imgs.push_back(d);
        send_pkg(imgs, "after reset (short case 1)");
        wait_router_idle();
        wait_for_drain();

        // case 2
        imgs.delete();
        imgs.push_back(a);
        imgs.push_back(b);
        send_package(imgs, "short: pkg_size 2, 1 image only", -1, 0, 4, TLAST_LAST, 196, 0, to);
        wait_delivered();
        wait_for_drain();
        hold_check("case 2", HOLD / 2);
        foreach (base[k]) base[k] = m_g4env.m_router.n_px_core[k];
        imgs.delete();
        imgs.push_back(c);
        // This package's pkg_size (1) differs inside the open package (2):
        // the DMA-input rule L-05 is off for it, on purpose (F-IR-20)
        m_g4cfg.dma_vif.stim_rules_on = 0;
        send_pkg(imgs, "new package of 1 while the short one is open");
        wait_router_idle();
        m_g4cfg.dma_vif.stim_rules_on = 1;
        wait_for_drain();
        if (m_g4env.m_router.n_px_core[1] - base[1] == IMG_PIXELS && m_g4env.m_router.n_px_core[0] == base[0])
            `uvm_info(get_name(), "FINDING (F-IR-22): the next package's image went to core 1 as image 1 of the short package; its pkg_size was ignored. Only a reset recovers a short package", UVM_LOW)
        else
            `uvm_error(get_name(), $sformatf("Case 2: the next image gave core 0 %0d and core 1 %0d pixels, expected 0 and %0d (taken into the open package)",
                                             m_g4env.m_router.n_px_core[0] - base[0], m_g4env.m_router.n_px_core[1] - base[1], IMG_PIXELS))
        imgs.delete();
        imgs.push_back(d);
        imgs.push_back(a);
        send_pkg(imgs, "clean package after case 2");
        wait_router_idle();
        wait_for_drain();

        if (m_g4env.m_router.n_pkg_cut != 1)
            `uvm_error(get_name(), $sformatf("Router model closed %0d packages at a reset, expected 1", m_g4env.m_router.n_pkg_cut))
        if (m_g4env.m_router.n_pkg_ok != 3)
            `uvm_error(get_name(), $sformatf("%0d packages completed correctly, expected 3", m_g4env.m_router.n_pkg_ok))
    endtask

    // Until every byte of the beats already accepted has reached its core
    // (the router still holds up to 4 bytes after the driver's last beat)
    task wait_delivered();
        int unsigned n = 0;
        repeat (3) @(m_cfg.clk_rst_vif.mon_cb);
        while (m_g4env.m_router.pending_px() > 0 && n < 10000) begin
            @(m_cfg.clk_rst_vif.mon_cb);
            n++;
        end
    endtask

    // For n cycles: busy high, s_axis_tready high (waiting for a beat), no
    // beat offered, no byte on any link
    task hold_check(string what, int unsigned n);
        virtual dma_if d = m_g4cfg.dma_vif;
        int unsigned   px0 [MAX_CORES];
        int unsigned   bad_busy = 0, bad_rdy = 0;
        foreach (px0[k]) px0[k] = m_g4env.m_router.n_px_core[k];
        repeat (n) begin
            @(d.mon_cb);
            if (d.mon_cb.busy !== 1'b1) bad_busy++;
            if (d.mon_cb.tready !== 1'b1) bad_rdy++;
        end
        if (bad_busy) `uvm_error(get_name(), $sformatf("%s: busy was low on %0d of %0d cycles while the package was short", what, bad_busy, n))
        if (bad_rdy)  `uvm_error(get_name(), $sformatf("%s: s_axis_tready was low on %0d of %0d cycles while the router waited", what, bad_rdy, n))
        for (int k = 0; k < m_cfg.num_cores; k++)
            if (m_g4env.m_router.n_px_core[k] != px0[k])
                `uvm_error(get_name(), $sformatf("%s: core %0d got %0d bytes while no beat came", what, k, m_g4env.m_router.n_px_core[k] - px0[k]))
        if (!bad_busy && !bad_rdy)
            `uvm_info(get_name(), $sformatf("%s: router still waiting after %0d cycles (busy high, s_axis_tready high, nothing moving)", what, n), UVM_LOW)
    endtask
endclass : g9_g4_short_package_test

//------------------------------------------------------------------------------
// g9_g4_pkg_zero_test (F-IR-12, open question for Group 7): pkg_size 0.
// The RTL leaves IDLE only when tvalid is high AND pkg_size_in is not 0, so
// with pkg_size 0 the router must stay idle: busy low, s_axis_tready low, no
// beat taken, nothing on any link. The driver gives up after 500 cycles
// (timeout), so the bench does not hang. Done twice (1 and 3 images offered),
// then a normal package must work and start on core 0.
//------------------------------------------------------------------------------
class g9_g4_pkg_zero_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_pkg_zero_test)

    int unsigned TIMEOUT = 500;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        image_t imgs [$];
        fork watch_dma(); join_none

        imgs.push_back(sample("mnist6"));
        zero_case("pkg_size 0, 1 image offered", imgs);
        imgs.push_back(sample("mnist0"));
        imgs.push_back(make_image(IMG_RANDOM));
        zero_case("pkg_size 0, 3 images offered", imgs);

        // A normal package afterwards: nothing left over from the refused ones
        imgs.delete();
        imgs.push_back(sample("mnist1"));
        imgs.push_back(make_image(IMG_CHECKER));
        send_pkg(imgs, "normal package after pkg_size 0");
        wait_router_idle();
        wait_for_drain();
        w_stop = 1;

        if (w_rise != 1)
            `uvm_error(get_name(), $sformatf("busy rose %0d times; expected once (only the normal package)", w_rise))
        if (m_g4env.m_router.n_pkg_ok != 1)
            `uvm_error(get_name(), $sformatf("%0d packages completed correctly, expected 1", m_g4env.m_router.n_pkg_ok))
    endtask

    task zero_case(string what, image_t imgs [$]);
        virtual dma_if d = m_g4cfg.dma_vif;
        bit            to, done = 0;
        int unsigned   busy_hi = 0, rdy_hi = 0, offered = 0;
        int unsigned   px0 [MAX_CORES];
        int unsigned   beats0 = m_g4env.m_router.n_beats;
        foreach (px0[k]) px0[k] = m_g4env.m_router.n_px_core[k];
        `uvm_info(get_name(), {what, ": the router must stay idle"}, UVM_LOW)
        // pkg_size 0 and a dropped tvalid break the DMA-input rules L-01 and
        // L-04 on purpose: they are off while this package is offered
        d.stim_rules_on = 0;
        fork
            begin
                send_package(imgs, what, 0, 0, 4, TLAST_LAST, -1, TIMEOUT, to);
                done = 1;
            end
            while (!done) begin
                @(d.mon_cb);
                if (d.mon_cb.tvalid === 1'b1) offered++;
                if (d.mon_cb.busy   === 1'b1) busy_hi++;
                if (d.mon_cb.tready === 1'b1) rdy_hi++;
            end
        join
        @(d.mon_cb);
        d.stim_rules_on = 1;
        if (!to)
            `uvm_error(get_name(), $sformatf("%s: the router took the data (driver did not time out)", what))
        if (busy_hi || rdy_hi)
            `uvm_error(get_name(), $sformatf("%s: busy high %0d cycles, s_axis_tready high %0d cycles; expected 0", what, busy_hi, rdy_hi))
        if (m_g4env.m_router.n_beats != beats0)
            `uvm_error(get_name(), $sformatf("%s: %0d beats accepted", what, m_g4env.m_router.n_beats - beats0))
        for (int k = 0; k < m_cfg.num_cores; k++)
            if (m_g4env.m_router.n_px_core[k] != px0[k])
                `uvm_error(get_name(), $sformatf("%s: core %0d got %0d bytes", what, k, m_g4env.m_router.n_px_core[k] - px0[k]))
        if (to && !busy_hi && !rdy_hi)
            `uvm_info(get_name(), $sformatf("%s: tvalid high for %0d cycles, router stayed idle (busy low, s_axis_tready low, no beat taken). Driver timed out as planned",
                                            what, offered), UVM_LOW)
        cycles(20);
    endtask
endclass : g9_g4_pkg_zero_test

//------------------------------------------------------------------------------
// g9_g4_big_package_test (F-IR-12): the largest package, pkg_size 1024
// (MAX_PACKAGE_SIZE; pkg_size_in is 11 bits). image_cnt counts to 1023 and
// the round robin must still give 512 images to each core.
// The images come from a pool of 16 (3 MNIST + 13 generated), so the Python
// model runs once per pool image; every result is still checked (the score
// check reuses the stored answer for an identical image). The router model
// checks all 802,816 bytes.
// Size can be lowered for a quick run: +G9_BIG_PKG=<n> (default 1024).
// In Questa the full size takes a long time (about 1.5 million cycles).
// Checks: one package OK with split 512 / 512, busy high for the whole
// package (one rise, one fall, 784 x 1024 bytes in between), every result
// exact.
//------------------------------------------------------------------------------
class g9_g4_big_package_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_big_package_test)

    int unsigned PKG = 1024;

    function new (string name, uvm_component parent);
        super.new(name, parent);
        idle_timeout_cycles  = 3000000;
        drain_timeout_cycles = 200000;
    endfunction

    virtual task run_traffic();
        image_t      pool [$];
        image_t      imgs [$];
        img_type_e   types [6] = '{IMG_RANDOM, IMG_SPARSE, IMG_CHECKER, IMG_STRIPES, IMG_IMPULSE, IMG_FULL};
        int unsigned n;
        if ($value$plusargs("G9_BIG_PKG=%d", n) && n >= 1 && n <= 1024) PKG = n;

        pool.push_back(sample("mnist0"));
        pool.push_back(sample("mnist6"));
        pool.push_back(sample("mnist1"));
        foreach (types[i]) pool.push_back(make_image(types[i]));
        while (pool.size() < 16) pool.push_back(make_image(IMG_RANDOM));
        for (int i = 0; i < PKG; i++) imgs.push_back(pool[i % pool.size()]);

        fork watch_dma(); join_none
        `uvm_info(get_name(), $sformatf("One package of %0d images (expect %0d on core 0, %0d on core 1)",
                                        PKG, (PKG + 1) / 2, PKG / 2), UVM_LOW)
        send_pkg(imgs, $sformatf("big package %0d", PKG));
        wait_router_idle();
        wait_for_drain();
        w_stop = 1;

        if (m_g4env.m_router.n_pkg_ok != 1)
            `uvm_error(get_name(), $sformatf("%0d packages completed correctly, expected 1", m_g4env.m_router.n_pkg_ok))
        if (w_rise != 1 || w_fall != 1)
            `uvm_error(get_name(), $sformatf("busy rose %0d and fell %0d times during one package", w_rise, w_fall))
        else if (w_period_px[0] != PKG * IMG_PIXELS)
            `uvm_error(get_name(), $sformatf("busy period carried %0d bytes, expected %0d", w_period_px[0], PKG * IMG_PIXELS))
        else
            `uvm_info(get_name(), $sformatf("busy stayed high for the whole package: %0d bytes, then fell %0d cycle after the last one",
                                            w_period_px[0], w_fall_lag[0]), UVM_LOW)
        if (m_env.m_scoreboard.n_exact != PKG)
            `uvm_error(get_name(), $sformatf("%0d of %0d results exact", m_env.m_scoreboard.n_exact, PKG))
        `uvm_info(get_name(), $sformatf("Pixels per core: %0d and %0d (%0d and %0d images). Python model run %0d times, stored answers reused %0d times",
                                        m_g4env.m_router.n_px_core[0], m_g4env.m_router.n_px_core[1],
                                        m_g4env.m_router.n_px_core[0] / IMG_PIXELS, m_g4env.m_router.n_px_core[1] / IMG_PIXELS,
                                        m_env.m_scoreboard.n_images - m_env.m_scoreboard.n_cache_hits, m_env.m_scoreboard.n_cache_hits), UVM_LOW)
    endtask
endclass : g9_g4_big_package_test

//------------------------------------------------------------------------------
// g9_g4_closure_test: grade 3's score/winner closure images through the router
//
// The 14 images grade 3 found by searching Group 7's model (closure_data/*.hex,
// see closure_data/README.txt), each one as its own 1-image package so it lands
// on core 0, where the grade 3 coverage (cg_score, cg_winner, cg_plus127)
// watches:
//   win0, win9            class 0 / class 9 wins
//   zero_c1 .. zero_c8    a score of exactly 0 for class 1..9
//   min_c1, min_c2, min_c5  a score of -128 for class 1, 2, 5
//   sat_c5                class 5 above +127 before clamping
// Then all 14 again as one package, so they also go through core 1 (and 2):
// the same scores must come out on every core.
// Checks: router model and scoreboard (Python model, +-1) as in every test.
// Plusarg +CLOSURE_DIR=<dir> (default closure_data).
//------------------------------------------------------------------------------
class g9_g4_closure_test extends g9_g4_base_test;
    `uvm_component_utils(g9_g4_closure_test)

    string closure_dir = "closure_data";
    string names[] = '{"win0", "win9",
                       "zero_c1", "zero_c2", "zero_c3", "zero_c4", "zero_c5",
                       "zero_c6", "zero_c7", "zero_c8",
                       "min_c1", "min_c2", "min_c5",
                       "sat_c5"};

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function bit load_hex(string f, output image_t img);
        logic [7:0] px [IMG_PIXELS];
        $readmemh(f, px);
        if ($isunknown(px[0]) || $isunknown(px[IMG_PIXELS-1])) return 0;
        foreach (px[p]) img[p] = px[p];
        return 1;
    endfunction

    virtual task run_traffic();
        string  d;
        image_t all [$];
        if ($value$plusargs("CLOSURE_DIR=%s", d)) closure_dir = d;

        `uvm_info(get_name(), "=== Part 1: each closure image as a 1-image package (core 0) ===", UVM_LOW)
        foreach (names[i]) begin
            image_t img;
            image_t one [$];
            string  f = $sformatf("%s/%s.hex", closure_dir, names[i]);
            if (!load_hex(f, img)) begin
                `uvm_error(get_name(), $sformatf("Could not read %s", f))
                continue;
            end
            all.push_back(img);
            one.push_back(img);
            send_pkg(one, names[i]);
            wait_router_idle();
            wait_for_drain();
        end

        `uvm_info(get_name(), $sformatf("=== Part 2: all %0d closure images as one package (every core) ===", all.size()), UVM_LOW)
        send_pkg(all, "closure, all cores");
        wait_router_idle();
    endtask
endclass : g9_g4_closure_test
