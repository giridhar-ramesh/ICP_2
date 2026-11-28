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
