//------------------------------------------------------------------------------
// Grade 3 tests (step 2). Run with  do run.do <test_name>
//------------------------------------------------------------------------------

//------------------------------------------------------------------------------
// g9_smoke_test: MNIST sample 6, the image Group 7 supplied an expected
// result for (-35 10 4 3 84 19 -18 9 41 39 -> class 4). No gaps, ready
// always high, so the latency should be the quoted 391 cycles.
//------------------------------------------------------------------------------
class g9_smoke_test extends g9_base_test;
    `uvm_component_utils(g9_smoke_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        send_sample("mnist6");
        wait_for_drain();
        if (m_env.m_scoreboard.last_latency != 391)
            `uvm_warning(get_name(), $sformatf("Latency %0d cycles, Group 7 quote 391 (FLATTEN_FIFO_DEPTH=128)",
                                               m_env.m_scoreboard.last_latency))
        else
            `uvm_info(get_name(), "Latency matches Group 7's 391 cycles", UVM_LOW)
    endtask
endclass : g9_smoke_test

//------------------------------------------------------------------------------
// g9_known_images_test: all three samples Group 7 supplied (0, 6, 1).
//   Round 1: back to back, no gaps, ready always high
//   Round 2: same images with random input gaps and random fc_out_ready
// The result for an image must not depend on the image before it, and
// stalls must not lose or repeat data.
//------------------------------------------------------------------------------
class g9_known_images_test extends g9_base_test;
    `uvm_component_utils(g9_known_images_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        ready_seq rdy;

        `uvm_info(get_name(), "Round 1: samples 0, 6, 1 back to back", UVM_LOW)
        send_sample("mnist0");
        send_sample("mnist6");
        send_sample("mnist1");
        wait_for_drain();

        `uvm_info(get_name(), "Round 2: same images with input gaps and output backpressure", UVM_LOW)
        rdy = ready_seq::type_id::create("rdy");
        rdy.mode    = READY_RANDOM;
        rdy.cycles  = 20000;
        rdy.low_pct = 40;
        fork
            rdy.start(m_env.m_result_agent[0].m_sqr);
        join_none
        send_sample("mnist1", 20);
        send_sample("mnist0", 20);
        send_sample("mnist6", 20);
    endtask
endclass : g9_known_images_test

//------------------------------------------------------------------------------
// g9_image_types_test  (F-CO-04, step 3: needs the Python reference model)
// Edge-value images, back to back, no stalls:
//   all 0, all 255, 4 impulses (one bright pixel in a corner, on an edge or in
//   the middle, picked at random), row/column stripes, checkerboard, sparse.
// Every result is compared with Group 7's Python model.
//------------------------------------------------------------------------------
class g9_image_types_test extends g9_base_test;
    `uvm_component_utils(g9_image_types_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        send_type(IMG_ZERO);
        send_type(IMG_FULL);
        repeat (4) send_type(IMG_IMPULSE);
        repeat (2) send_type(IMG_STRIPES);
        send_type(IMG_CHECKER);
        repeat (2) send_type(IMG_SPARSE);
    endtask
endclass : g9_image_types_test

//------------------------------------------------------------------------------
// g9_random_test  (F-CO-01, F-CO-08/09/10, step 3: needs the Python model)
// 20 generated images of random type, each with a random input-gap chance
// of 0-30 %, while fc_out_ready is random (30 % low). Run it with several
// seeds; it is the start of the grade 3 regression.
//------------------------------------------------------------------------------
class g9_random_test extends g9_base_test;
    `uvm_component_utils(g9_random_test)

    int unsigned n_images = 20;

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        ready_seq rdy = ready_seq::type_id::create("rdy");
        rdy.mode    = READY_RANDOM;
        rdy.cycles  = 1000000;
        rdy.low_pct = 30;
        fork
            rdy.start(m_env.m_result_agent[0].m_sqr);
        join_none
        repeat (n_images) send_random($urandom_range(30));
    endtask
endclass : g9_random_test

//------------------------------------------------------------------------------
// g9_repeat_test  (F-CO-02 / F-CO-03 investigation)
// g9_image_types_test showed two identical stripes images, sent back to back,
// giving different scores. This test sends the SAME image four times per type:
//   #1, #2  back to back (as in g9_image_types_test)
//   #3      after waiting for the result of #2 (core idle in between)
//   #4      after a reset
// All four must give identical scores that match the Python model. A
// difference only on #2 points at state carried over from the previous image.
// Before each group a different "previous" image (all 255) is sent first.
//------------------------------------------------------------------------------
class g9_repeat_test extends g9_base_test;
    `uvm_component_utils(g9_repeat_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        img_type_e types[] = '{IMG_STRIPES, IMG_CHECKER, IMG_SPARSE, IMG_RANDOM};
        image_t    full    = make_image(IMG_FULL);
        foreach (types[i]) begin
            image_t img = make_image(types[i]);
            string  t   = types[i].name();
            `uvm_info(get_name(), $sformatf("=== %s: previous image all-255, then the same %s image 4 times ===", t, t), UVM_LOW)
            send_pixels(full, "prev_full");
            send_pixels(img, {t, "_1_after_full"});
            send_pixels(img, {t, "_2_back_to_back"});
            wait_for_drain();
            send_pixels(img, {t, "_3_after_idle"});
            wait_for_drain();
            do_reset(0, 10);
            send_pixels(img, {t, "_4_after_reset"});
            wait_for_drain();
        end
    endtask
endclass : g9_repeat_test

//------------------------------------------------------------------------------
// g9_reset_test  (F-CO-14 reset mid-image, F-X-01 reset to idle)
// Resets the core at the three moments in V-plan v2 section 4 "Reset cases",
// then sends a clean image that must give the correct result:
//   case 1  reset while pixels are going in      (about 300 pixels into mnist6)
//   case 2  reset while the core is computing     (100 cycles after the last pixel)
//   case 3  reset while a result is waiting       (fc_out_ready held low)
// After every reset the core must raise s_axis_tready again, must not offer
// fc_out_valid during or right after reset (assertions in result_if), and
// must not produce a result for the image that was cut off (the scoreboard
// flags any result with no image pending).
//------------------------------------------------------------------------------
class g9_reset_test extends g9_base_test;
    `uvm_component_utils(g9_reset_test)

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual task run_traffic();
        bit seen;

        `uvm_info(get_name(), "=== Case 1: reset while pixels are going in (mnist6), then mnist0 ===", UVM_LOW)
        fork
            send_sample("mnist6");
            do_reset(300, 10);
        join
        check_ready_after_reset();
        cycles(20);
        send_sample("mnist0");
        wait_for_drain();

        `uvm_info(get_name(), "=== Case 2: reset while the core is computing (mnist6), then mnist1 ===", UVM_LOW)
        send_sample("mnist6");
        do_reset(100, 10);
        check_ready_after_reset();
        cycles(20);
        send_sample("mnist1");
        wait_for_drain();

        `uvm_info(get_name(), "=== Case 3: reset while a result is waiting (mnist0, ready low), then mnist6 ===", UVM_LOW)
        void'(start_ready(READY_LOW, 4000));
        send_sample("mnist0");
        wait_result_valid(seen, 3000);
        if (!seen)
            `uvm_error(get_name(), "Case 3: core never offered a result, so the reset could not hit a waiting result")
        else begin
            cycles(50);
            if (m_cfg.result_vif[0].mon_cb.valid !== 1'b1)
                `uvm_error(get_name(), "Case 3: fc_out_valid dropped before fc_out_ready (F-CO-09)")
            `uvm_info(get_name(), "Case 3: result is waiting, applying reset now", UVM_LOW)
        end
        do_reset(0, 10);
        if (m_cfg.result_vif[0].mon_cb.valid === 1'b1)
            `uvm_error(get_name(), "Case 3: fc_out_valid still high after reset (F-X-01)")
        check_ready_after_reset();
        cycles(20);
        send_sample("mnist6");
    endtask
endclass : g9_reset_test

//------------------------------------------------------------------------------
// g9_backpressure_test  (F-CO-09 output backpressure, F-CO-10 input stall)
// fc_out_ready is held low for 20000 cycles while four images are sent.
// The core cannot hand over its first result, so it must
//   - keep fc_out_valid high and fc_out_data stable (assertions in result_if)
//   - stop taking pixels: s_axis_tready low for a long stretch (F-CO-10)
//   - after ready returns, give all four results, correct and in order.
// The test measures the longest input stall and how long the result waited.
//------------------------------------------------------------------------------
class g9_backpressure_test extends g9_base_test;
    `uvm_component_utils(g9_backpressure_test)

    int unsigned ready_low_cycles = 20000;
    int unsigned in_stall_max;     // longest run of valid && !ready on the input
    int unsigned res_wait;         // cycles fc_out_valid was high with ready low
    bit          watching;

    function new (string name, uvm_component parent);
        super.new(name, parent);
        drain_timeout_cycles = 100000;
    endfunction

    // Count stalls on the input and waiting time on the output
    task watch();
        int unsigned run = 0;
        while (watching) begin
            @(m_cfg.pix_vif[0].mon_cb);
            if (m_cfg.pix_vif[0].mon_cb.valid === 1'b1 && m_cfg.pix_vif[0].mon_cb.ready !== 1'b1) begin
                run++;
                if (run > in_stall_max) in_stall_max = run;
            end else run = 0;
            if (m_cfg.result_vif[0].mon_cb.valid === 1'b1 && m_cfg.result_vif[0].mon_cb.ready !== 1'b1)
                res_wait++;
        end
    endtask

    virtual task run_traffic();
        watching = 1;
        fork watch(); join_none
        `uvm_info(get_name(), $sformatf("fc_out_ready held low for %0d cycles while 4 images are sent", ready_low_cycles), UVM_LOW)
        void'(start_ready(READY_LOW, ready_low_cycles));
        send_sample("mnist0");
        send_sample("mnist6");
        send_sample("mnist1");
        send_sample("mnist0");
        wait_for_drain();
        watching = 0;

        `uvm_info(get_name(), $sformatf("Longest input stall (s_axis_tready low while tvalid high): %0d cycles", in_stall_max), UVM_LOW)
        `uvm_info(get_name(), $sformatf("Cycles a result waited with fc_out_ready low: %0d", res_wait), UVM_LOW)
        if (in_stall_max < 1000)
            `uvm_error(get_name(), $sformatf("F-CO-10: expected the core to stop taking pixels for a long time, longest stall only %0d cycles", in_stall_max))
        else
            `uvm_info(get_name(), "F-CO-10: core stopped taking pixels while its result could not leave", UVM_LOW)
        if (res_wait < 1000)
            `uvm_error(get_name(), $sformatf("F-CO-09: expected a result to wait a long time, only %0d cycles", res_wait))
        else
            `uvm_info(get_name(), "F-CO-09: result held while fc_out_ready was low (data stability checked by result_if assertions)", UVM_LOW)
    endtask
endclass : g9_backpressure_test
