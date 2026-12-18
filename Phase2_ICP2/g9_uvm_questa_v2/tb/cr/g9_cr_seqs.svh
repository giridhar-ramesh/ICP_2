//------------------------------------------------------------------------------
// Sequences for the random test  (constrained-random round 1, 18 Dec)
//
//   ready_burst_seq  K2: an fc_out_ready pattern built from the existing
//                    ready_item modes (runs on the result agent's sequencer)
//   reset_state_seq  K3: waits until the probe shows a target FSM state or
//                    stall, then resets (runs on the reset agent's sequencer)
//------------------------------------------------------------------------------

class ready_burst_seq extends uvm_sequence #(ready_item);
    `uvm_object_utils(ready_burst_seq)

    g9_rdy_e     rdy_mode    = RDY_HIGH;
    int unsigned low_pct     = 30;
    int unsigned rand_len    = 1000;
    int unsigned burst_low   = 100;
    int unsigned burst_high  = 10;
    int unsigned burst_count = 1;
    bit          done        = 0;

    function new (string name = "ready_burst_seq");
        super.new(name);
    endfunction

    task body();
        case (rdy_mode)
            RDY_HIGH : ;   // nothing: the driver keeps ready high on its own
            RDY_RAND : send(READY_RANDOM, rand_len, low_pct);
            RDY_BURST: repeat (burst_count) begin
                           send(READY_LOW,    burst_low,  0);
                           send(READY_ALWAYS, burst_high, 0);
                       end
        endcase
        done = 1;
    endtask

    task send(ready_mode_e m, int unsigned n, int unsigned pct);
        req = ready_item::type_id::create("req");
        start_item(req);
        if (!req.randomize() with { mode == m; cycles == n; low_pct == pct; })
            `uvm_fatal(get_name(), "Failed to randomize ready_item")
        finish_item(req);
    endtask
endclass : ready_burst_seq


class reset_state_seq extends uvm_sequence #(reset_item);
    `uvm_object_utils(reset_state_seq)

    virtual g9_probe_if probe;
    g9_rst_target_e     target      = CR_RST_FC_WAIT;
    int unsigned        offset      = 0;      // cycles after the target is seen
    int unsigned        length      = 1;
    bit                 twice       = 0;
    int unsigned        gap         = 10;
    int unsigned        timeout     = 20000;  // give up if the target never shows
    int unsigned        stall_min   = 20;     // L6/L7 targets: stalled this long first
    bit                 fired       = 0;
    bit                 done        = 0;

    function new (string name = "reset_state_seq");
        super.new(name);
    endfunction

    // Does the probe show the target right now?
    function bit at_target(ref int unsigned stall_cnt);
        case (target)
            CR_RST_MID_IMAGE  : return probe.mon_cb.in_addr inside {[1:782]};
            CR_RST_CONV_ROUND1: return probe.mon_cb.conv_state == 1'b1;
            CR_RST_FC_WAIT    : return probe.mon_cb.fc_state == 2'd1;
            CR_RST_FC_COMPUTE : return probe.mon_cb.fc_state == 2'd2;
            CR_RST_FC_DONE    : return probe.mon_cb.fc_state == 2'd3;
            CR_RST_L6_STALL   : begin
                stall_cnt = (probe.mon_cb.l6_valid && !probe.mon_cb.l6_ready) ? stall_cnt + 1 : 0;
                return stall_cnt >= stall_min;
            end
            CR_RST_L7_STALL   : begin
                stall_cnt = (probe.mon_cb.l7_valid && !probe.mon_cb.l7_ready) ? stall_cnt + 1 : 0;
                return stall_cnt >= stall_min;
            end
            default           : return 0;
        endcase
    endfunction

    task body();
        int unsigned n = 0, stall_cnt = 0;
        if (target == CR_RST_NONE) begin done = 1; return; end
        if (probe == null) `uvm_fatal(get_name(), "No probe interface set")
        // Wait for the target (only while out of reset)
        do begin
            @(probe.mon_cb);
            n++;
            if (probe.mon_cb.rst_n !== 1'b1) stall_cnt = 0;
        end while (!(probe.mon_cb.rst_n === 1'b1 && at_target(stall_cnt)) && n < timeout);

        if (n >= timeout) begin
            `uvm_info(get_name(), $sformatf("Reset target %s not seen within %0d cycles, no reset",
                                            target.name(), timeout), UVM_LOW)
            done = 1;
            return;
        end
        `uvm_info(get_name(), $sformatf("Reset target %s seen, reset in %0d cycles for %0d cycles",
                                        target.name(), offset, length), UVM_LOW)
        do_one(offset, length);
        fired = 1;
        if (twice) begin
            `uvm_info(get_name(), $sformatf("Second reset after %0d cycles", gap), UVM_LOW)
            do_one(gap, length);
        end
        done = 1;
    endtask

    task do_one(int unsigned d, int unsigned len);
        reset_seq rst = reset_seq::type_id::create("rst");
        if (!rst.randomize() with { delay == d; length == len; })
            `uvm_fatal(get_name(), "Failed to randomize reset_seq")
        rst.start(m_sequencer, this);
    endtask
endclass : reset_state_seq
