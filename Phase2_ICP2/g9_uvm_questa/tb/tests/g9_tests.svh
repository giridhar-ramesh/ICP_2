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
