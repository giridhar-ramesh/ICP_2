//------------------------------------------------------------------------------
// g9_cr_coverage  (constrained-random round 1, 18 Dec)
//
// Bins that prove each random knob reached its corners. Measured from the
// pins and the probe, not from what the test asked for, so a knob that was
// asked for but never happened shows up as a hole.
//
//   cg_scen       scenario of each image, crossed with its ready pattern
//                 (sampled by the test: the scenario is a test decision)
//   cg_spacing    idle cycles between the last pixel of one image and the first
//                 pixel of the next: 0 / 1..389 / 390..394 (around the 392
//                 latency) / 395+
//   cg_ready_cr   fc_out_ready low periods (1..10 / 11..999 / 1000+), crossed
//                 with whether an image was half sent at the time
//   cg_reset_cr   on the edge that first samples rst_n low: the FSM states,
//                 mid-image, stalls on L6/L7; crossed with reset length
//   cg_fifo_fill  fill level of the input, maxpool and flatten FIFOs, sampled
//                 when a count changes; the top bins are the real maximums
//   cg_depth      FLATTEN_FIFO_DEPTH of this run (merged over the regression):
//                 128 and 512 (19 Dec)
//------------------------------------------------------------------------------
class g9_cr_coverage extends uvm_component;
    `uvm_component_utils(g9_cr_coverage)

    virtual pix_if      pv;
    virtual result_if   rv;
    virtual g9_probe_if probe;
    int unsigned        depth = 128;   // FLATTEN_FIFO_DEPTH

    // Values sampled at the reset edge, used when the reset is released
    bit         r_conv_round1, r_mid_image, r_l6_stall, r_l7_stall;
    logic [1:0] r_fc_state;

    covergroup cg_scen with function sample(g9_scen_e s, g9_rdy_e r);
        option.per_instance = 1;
        cp_scen : coverpoint s;
        cp_rdy  : coverpoint r;
        x_scen_rdy : cross cp_scen, cp_rdy {
            // the plan fixes these: burst never uses ready bursts, stall always does
            ignore_bins burst_no_bursts = binsof(cp_scen) intersect {SC_BURST}   && binsof(cp_rdy) intersect {RDY_BURST};
            ignore_bins trickle_no_burst = binsof(cp_scen) intersect {SC_TRICKLE} && binsof(cp_rdy) intersect {RDY_BURST};
            ignore_bins stall_only_burst = binsof(cp_scen) intersect {SC_STALL}  && binsof(cp_rdy) intersect {RDY_HIGH, RDY_RAND};
        }
    endgroup

    covergroup cg_spacing with function sample(int unsigned sp);
        option.per_instance = 1;
        cp_spacing : coverpoint sp {
            bins back_to_back = {0};
            bins overlap      = {[1:389]};
            bins near_latency = {[390:394]};   // next image starts right as the last result is due
            bins alone        = {[395:$]};
        }
    endgroup

    covergroup cg_ready_cr with function sample(int unsigned len, bit img_half_sent);
        option.per_instance = 1;
        cp_len : coverpoint len {
            bins short_low = {[1:10]};
            bins long_low  = {[11:999]};
            bins very_long = {[1000:$]};
        }
        cp_mid_image : coverpoint img_half_sent;
        x_len_mid : cross cp_len, cp_mid_image;
    endgroup

    covergroup cg_reset_cr with function sample(bit conv_round1, logic [1:0] fc_state, bit mid_image,
                                                bit l6_stall, bit l7_stall, int unsigned len);
        option.per_instance = 1;
        cp_conv  : coverpoint conv_round1 { bins idle = {0}; bins round1 = {1}; }
        cp_fc    : coverpoint fc_state    { bins idle = {0}; bins wait_input = {1}; bins compute = {2}; bins done = {3}; }
        cp_mid   : coverpoint mid_image   { bins hit = {1}; }
        cp_l6    : coverpoint l6_stall    { bins hit = {1}; }
        cp_l7    : coverpoint l7_stall    { bins hit = {1}; }
        cp_len   : coverpoint len         { bins one = {1}; bins short_rst = {[2:5]}; bins long_rst = {[6:20]}; }
        x_fc_len : cross cp_fc, cp_len;
    endgroup

    covergroup cg_in_fill with function sample(int unsigned c);
        option.per_instance = 1;
        cp_fill : coverpoint c { bins empty = {0}; bins part = {[1:3]}; bins full = {4}; }
    endgroup

    covergroup cg_mp_fill with function sample(int unsigned c);
        option.per_instance = 1;
        // stalls at 6; 8 = 6 plus the 2 words already in the pipeline (worst case of M-04)
        // 23 Dec: 8 is the theoretical worst case only. The moment it needs
        // (6 stored + 2 words in the gather pipeline) is hit, SVA cover
        // c_fullest, but the 2x2 pooling never emits both of those words into
        // the FIFO before the stall takes effect: 7 is the most seen in 30+
        // seeds (7243 stalls). The safety side is checked every cycle by
        // a_fifo_room / a_no_push_full. So 8 is excluded, with this reason.
        cp_fill : coverpoint c { bins empty = {0}; bins part = {[1:5]}; bins at_stall = {6}; bins seven = {7};
                                 ignore_bins worst = {8}; }
    endgroup

    covergroup cg_flat_fill (int unsigned d) with function sample(int unsigned c);
        option.per_instance = 1;
        // in_ready is high up to d-2, so one more push gives d-1: the real maximum
        cp_fill : coverpoint c {
            bins empty    = {0};
            bins part     = {[1:(d > 2 ? d - 2 : 1)]};
            bins at_limit = {d - 1};
            ignore_bins over = {[d:$]};   // only B-02 (depth 1) can get here
        }
    endgroup

    covergroup cg_depth with function sample(int unsigned d);
        option.per_instance = 1;
        // 19 Dec: only 128 and 512 are run (latency at other depths is an open
        // question, see regression_cr2.do), so only those two are bins
        cp_depth : coverpoint d { bins d[] = {128, 512}; bins other = default; }
    endgroup

    function new (string name, uvm_component parent);
        super.new(name, parent);
        cg_scen     = new();
        cg_spacing  = new();
        cg_ready_cr = new();
        cg_reset_cr = new();
        cg_in_fill  = new();
        cg_mp_fill  = new();
        cg_depth    = new();
        // An embedded covergroup must be built in new(), so the depth (set by
        // tb_top_cr in the config db at time 0) is read here, not in build_phase
        void'(uvm_config_db #(int unsigned)::get(null, "", "flatten_depth", depth));
        cg_flat_fill = new(depth);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual g9_probe_if)::get(this, "", "probe_vif", probe))
            `uvm_fatal(get_name(), "No probe_vif in config db (run with tb_top_cr)")
    endfunction

    function void sample_scen(g9_scen_e s, g9_rdy_e r);
        cg_scen.sample(s, r);
    endfunction

    task run_phase(uvm_phase phase);
        int unsigned cnt = 0;            // pixels of the current image accepted
        int unsigned idle = 0;           // cycles since the last pixel of an image
        bit          after_img = 0;      // an image has ended and the next not started
        int unsigned rlow = 0;           // fc_out_ready low run
        bit          rlow_mid = 0;       // an image was half sent during that run
        int unsigned rst_len = 0;
        bit          rst_prev = 1;
        bit          l6_stall_q = 0, l7_stall_q = 0;   // stall seen on the previous cycle
        int unsigned in_prev = 0, mp_prev = 0, flat_prev = 0;

        cg_depth.sample(depth);
        forever begin
            @(probe.mon_cb);

            //---------------- reset ----------------
            if (probe.mon_cb.rst_n !== 1'b1) begin
                if (rst_prev) begin
                    // first edge that samples rst_n low: these states go to IDLE now
                    r_conv_round1 = probe.mon_cb.conv_state;
                    r_fc_state    = probe.mon_cb.fc_state;
                    r_mid_image   = (cnt > 0);
                    // stall on the cycle BEFORE reset, as SVA c_reset_in_stall
                    // does: conv_top (L6) has an asynchronous reset, so its
                    // valid is already 0 on the first edge that sees rst_n low
                    // (cp_l6 stayed at 0 while the SVA cover was hit)
                    r_l6_stall    = l6_stall_q;
                    r_l7_stall    = l7_stall_q;
                    rst_len       = 0;
                end
                rst_len++;
                rst_prev = 0;
                cnt = 0; idle = 0; after_img = 0; rlow = 0; rlow_mid = 0;
                continue;
            end
            if (!rst_prev) begin
                cg_reset_cr.sample(r_conv_round1, r_fc_state, r_mid_image, r_l6_stall, r_l7_stall, rst_len);
                `uvm_info(get_name(), $sformatf("Reset of %0d cycles hit: conv=%0d fc_state=%0d mid_image=%0d L6 stall=%0d L7 stall=%0d",
                                                rst_len, r_conv_round1, r_fc_state, r_mid_image, r_l6_stall, r_l7_stall), UVM_MEDIUM)
            end
            rst_prev = 1;
            l6_stall_q = probe.mon_cb.l6_valid && !probe.mon_cb.l6_ready;
            l7_stall_q = probe.mon_cb.l7_valid && !probe.mon_cb.l7_ready;

            //---------------- spacing between images ----------------
            if (pv.mon_cb.valid === 1'b1 && pv.mon_cb.ready === 1'b1) begin
                if (cnt == 0 && after_img) cg_spacing.sample(idle);
                after_img = 0;
                if (cnt == IMG_PIXELS - 1) begin
                    cnt = 0; idle = 0; after_img = 1;
                end else cnt++;
            end else if (after_img && cnt == 0) idle++;

            //---------------- fc_out_ready low periods ----------------
            if (rv.mon_cb.ready !== 1'b1) begin
                rlow++;
                if (cnt > 0) rlow_mid = 1;
            end else if (rlow > 0) begin
                cg_ready_cr.sample(rlow, rlow_mid);
                rlow = 0; rlow_mid = 0;
            end

            //---------------- FIFO fill levels (on change) ----------------
            if (probe.mon_cb.in_fifo_count   != in_prev)   cg_in_fill.sample(probe.mon_cb.in_fifo_count);
            if (probe.mon_cb.mp_fifo_count   != mp_prev)   cg_mp_fill.sample(probe.mon_cb.mp_fifo_count);
            if (probe.mon_cb.flat_fifo_count != flat_prev) cg_flat_fill.sample(probe.mon_cb.flat_fifo_count);
            in_prev   = probe.mon_cb.in_fifo_count;
            mp_prev   = probe.mon_cb.mp_fifo_count;
            flat_prev = probe.mon_cb.flat_fifo_count;
        end
    endtask

    function void report_phase(uvm_phase phase);
        $display("");
        $display("================ Random-stimulus coverage (round 1) ================");
        $display("  cg_scen      %6.2f %%", cg_scen.get_inst_coverage());
        $display("  cg_spacing   %6.2f %%", cg_spacing.get_inst_coverage());
        $display("  cg_ready_cr  %6.2f %%", cg_ready_cr.get_inst_coverage());
        $display("  cg_reset_cr  %6.2f %%", cg_reset_cr.get_inst_coverage());
        $display("  cg_in_fill   %6.2f %%", cg_in_fill.get_inst_coverage());
        $display("  cg_mp_fill   %6.2f %%", cg_mp_fill.get_inst_coverage());
        $display("  cg_flat_fill %6.2f %%  (FLATTEN_FIFO_DEPTH = %0d)", cg_flat_fill.get_inst_coverage(), depth);
        $display("=====================================================================");
    endfunction
endclass : g9_cr_coverage
