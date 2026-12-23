//------------------------------------------------------------------------------
// g9_g4_coverage: grade 4 functional coverage (plan section 8)
//
// Watches the DUT pins through the bench interfaces once per clock: the DMA
// input (dma_if), every router-to-core link (pix_if) and every core's result
// port (result_if). It needs no transaction from the agents, so it works the
// same in directed and random tests. Everything is counted from handshakes,
// the same way the router model and the router checker count.
//
//   cg_pkg         completed packages by size: 1, 2, 3, 4-5, 6-20, 1024
//   cg_route_coreK every core got an image, and the last image of some
//                  package (one instance per core)
//   cg_router_fsm  package start after idle, package end, back-to-back start
//                  (busy low exactly 1 cycle)
//   cg_dma         idle cycles before a beat inside a package: 0, 1-3, 4-20,
//                  21+; tlast position per package: last beat, one early,
//                  another beat, missing
//   cg_stall_g4    a link stalled (core not ready, byte waiting): short 1-15,
//                  long 16-999, very long 1000+ cycles; with the next core
//                  ready or also blocked at the end of the stall (N > 1)
//   cg_parallel    images in the cores: both computing, one computing while
//                  another is idle (N > 1)
//   cg_reset_g4    reset hits: idle, mid-beat, at an image boundary,
//                  mid-package; and whether a core was stalled at that moment
//   cg_reset_next_coreK  the non-idle reset kinds, for each core that was
//                  next to receive (one instance per core)
//   cg_limits      highest image index reached in a completed package: 0, 1,
//                  2, 3-4, 5-19, 1023 (image_cnt = pkg_size - 1 per class)
//
// The grade 3 groups stay in g9_coverage. Not counted here: pkg_size 21..1023
// (no bin, the plan's classes stop at 20 for random runs plus 1024).
//------------------------------------------------------------------------------
typedef enum {G4_FSM_START_IDLE, G4_FSM_END, G4_FSM_BACK_TO_BACK} g4_fsm_ev_e;
typedef enum {G4_TL_LAST, G4_TL_EARLY, G4_TL_OTHER, G4_TL_NONE} g4_tlast_e;
typedef enum {G4_RST_IDLE, G4_RST_MID_BEAT, G4_RST_IMG_BOUNDARY, G4_RST_MID_PKG} g4_rst_e;

// One instance per core, so the bins do not depend on the core count
covergroup g4_cg_route_core (string nm) with function sample(bit got, bit last);
    option.per_instance = 1;
    option.name = nm;
    cp_image    : coverpoint got      { bins got_image = {1}; }
    cp_last_img : coverpoint last     { bins got_last_image = {1}; }
endgroup

covergroup g4_cg_reset_core (string nm) with function sample(g4_rst_e where);
    option.per_instance = 1;
    option.name = nm;
    cp_where : coverpoint where {
        bins mid_beat     = {G4_RST_MID_BEAT};
        bins img_boundary = {G4_RST_IMG_BOUNDARY};
        bins mid_pkg      = {G4_RST_MID_PKG};
    }
endgroup

class g9_g4_coverage extends uvm_component;
    `uvm_component_utils(g9_g4_coverage)

    int unsigned       num_cores = 2;
    virtual dma_if     dma_vif;
    virtual pix_if     pix_vif    [MAX_CORES];
    virtual result_if  result_vif [MAX_CORES];

    //--------------------------------------------------------------------------
    // Covergroups
    //--------------------------------------------------------------------------
    covergroup cg_pkg with function sample(int unsigned size);
        option.per_instance = 1;
        cp_size : coverpoint size {
            bins one     = {1};
            bins two     = {2};
            bins three   = {3};
            bins four5   = {[4:5]};
            bins six20   = {[6:20]};
            bins max1024 = {1024};
        }
    endgroup

    covergroup cg_router_fsm with function sample(g4_fsm_ev_e e);
        option.per_instance = 1;
        cp_ev : coverpoint e;
    endgroup

    covergroup cg_dma_gap with function sample(int unsigned gap);
        option.per_instance = 1;
        cp_gap : coverpoint gap {
            bins none   = {0};
            bins short_ = {[1:3]};
            bins mid    = {[4:20]};
            bins long_  = {[21:$]};
        }
    endgroup

    covergroup cg_dma_tlast with function sample(g4_tlast_e t);
        option.per_instance = 1;
        cp_tlast : coverpoint t;
    endgroup

    covergroup cg_stall_g4 (int n) with function sample(int unsigned len, bit next_ready);
        option.per_instance = 1;
        cp_len : coverpoint len {
            bins short_    = {[1:15]};
            bins long_     = {[16:999]};
            bins very_long = {[1000:$]};
        }
        cp_next : coverpoint next_ready iff (n > 1) {
            option.weight = (n > 1);     // no neighbour with 1 core
            bins next_ready   = {1};
            bins both_blocked = {0};
        }
    endgroup

    covergroup cg_parallel with function sample(int unsigned n_computing, int unsigned n_cores);
        option.per_instance = 1;
        cp_par : coverpoint n_computing iff (n_cores > 1) {
            bins one_idle_one_busy = {1};
            bins both_or_more_busy = {[2:$]};
        }
    endgroup

    covergroup cg_reset_g4 with function sample(g4_rst_e where, bit core_stalled);
        option.per_instance = 1;
        cp_where : coverpoint where;
        cp_stall : coverpoint core_stalled { bins stalled = {1}; }
    endgroup

    covergroup cg_limits with function sample(int unsigned last_img);
        option.per_instance = 1;
        cp_last : coverpoint last_img {
            bins i0    = {0};
            bins i1    = {1};
            bins i2    = {2};
            bins i3_4  = {[3:4]};
            bins i5_19 = {[5:19]};
            bins i1023 = {1023};
        }
    endgroup

    g4_cg_route_core cg_route_k [MAX_CORES];
    g4_cg_reset_core cg_reset_k [MAX_CORES];

    //--------------------------------------------------------------------------
    // Embedded covergroups must be built in new(). The core count comes from
    // the config db: g9_g4_env sets "num_cores" for this component before it
    // creates it.
    function new (string name, uvm_component parent);
        super.new(name, parent);
        void'(uvm_config_db #(int unsigned)::get(parent, name, "num_cores", num_cores));
        cg_pkg        = new();
        cg_router_fsm = new();
        cg_dma_gap    = new();
        cg_dma_tlast  = new();
        cg_stall_g4   = new(num_cores);
        cg_parallel   = new();
        cg_reset_g4   = new();
        cg_limits     = new();
        cg_pkg.set_inst_name("cg_pkg");
        cg_router_fsm.set_inst_name("cg_router_fsm");
        cg_dma_gap.set_inst_name("cg_dma_gap");
        cg_dma_tlast.set_inst_name("cg_dma_tlast");
        cg_stall_g4.set_inst_name("cg_stall_g4");
        cg_parallel.set_inst_name("cg_parallel");
        cg_reset_g4.set_inst_name("cg_reset_g4");
        cg_limits.set_inst_name("cg_limits");
        for (int k = 0; k < num_cores; k++) begin
            cg_route_k[k] = new($sformatf("cg_route_core%0d", k));
            cg_reset_k[k] = new($sformatf("cg_reset_next_core%0d", k));
        end
    endfunction

    //--------------------------------------------------------------------------
    // Per-clock watcher
    //--------------------------------------------------------------------------
    // DMA side
    bit          pb;                 // busy last cycle
    int unsigned idle_len;           // cycles busy was low before a rise
    int unsigned gap;                // tvalid-low cycles inside a package
    // package bookkeeping (beats are given to packages by counting, as in the
    // router model: the next package's first beat can come before its start)
    bit          pk_active;
    int unsigned pk_size, pk_total, pk_beats;
    int          pk_tlast;           // beat index of the first tlast, -1 none
    int unsigned pre_beats;
    int          pre_tlast;
    int unsigned done_size;          // size of the package whose bytes are being delivered
    // link side
    int unsigned px_in_img, img_in_pkg;
    int unsigned stall_len [MAX_CORES];
    int unsigned stall_max [MAX_CORES];   // longest link stall per core, for the report
    int unsigned px_core   [MAX_CORES];   // bytes of the image now arriving on core k
    int          inflight  [MAX_CORES];   // images fully delivered minus results out
    int unsigned n_par_prev;

    bit prst = 0;                    // rst_n was high last cycle (0: power-on reset is not counted)

    task run_phase(uvm_phase phase);
        idle_len  = 2;
        pre_tlast = -1;
        forever begin
            @(dma_vif.mon_cb);
            if (dma_vif.mon_cb.rst_n !== 1'b1) begin
                // first reset cycle: classify where the reset hit, then clear
                if (prst) sample_reset();
                prst = 0;
                clear_state();
                continue;
            end
            prst = 1;
            watch_dma();
            watch_links();
            watch_results();
            pb = (dma_vif.mon_cb.busy === 1'b1);
        end
    endtask

    function void sample_reset();
        g4_rst_e     w;
        bit          stalled = 0;
        int unsigned next = img_in_pkg % num_cores;
        if (dma_vif.mon_cb.busy !== 1'b1) begin
            w    = G4_RST_IDLE;
            next = 0;
        end else if (px_in_img % 4 != 0)                  w = G4_RST_MID_BEAT;
        else if (px_in_img == 0 && img_in_pkg > 0)        w = G4_RST_IMG_BOUNDARY;
        else                                              w = G4_RST_MID_PKG;
        for (int k = 0; k < num_cores; k++) begin
            if (result_vif[k].mon_cb.valid === 1'b1 && result_vif[k].mon_cb.ready !== 1'b1) stalled = 1;
            if (stall_len[k] >= 64) stalled = 1;
        end
        cg_reset_g4.sample(w, stalled);
        if (w != G4_RST_IDLE) cg_reset_k[next].sample(w);
    endfunction

    function void clear_state();
        pk_active = 0;
        pre_beats = 0;
        pre_tlast = -1;
        gap       = 0;
        px_in_img = 0;
        img_in_pkg = 0;
        pb        = 0;
        idle_len  = 2;
        for (int k = 0; k < MAX_CORES; k++) begin
            stall_len[k] = 0;
            px_core[k]   = 0;
            inflight[k]  = 0;
        end
    endfunction

    function void watch_dma();
        bit busy = (dma_vif.mon_cb.busy === 1'b1);
        // router FSM edges
        if (busy && !pb) begin
            cg_router_fsm.sample((idle_len == 1) ? G4_FSM_BACK_TO_BACK : G4_FSM_START_IDLE);
            idle_len = 0;
        end
        if (!busy && pb) cg_router_fsm.sample(G4_FSM_END);
        if (!busy) idle_len++;
        // package start: the RTL's condition (busy low, tvalid, pkg_size != 0)
        if (!busy && dma_vif.mon_cb.tvalid === 1'b1 && dma_vif.mon_cb.pkg_size != 0) begin
            pk_active = 1;
            pk_size   = dma_vif.mon_cb.pkg_size;
            pk_total  = 196 * pk_size;
            pk_beats  = pre_beats;
            pk_tlast  = pre_tlast;
            pre_beats = 0;
            pre_tlast = -1;
            gap       = 0;
        end
        // beats
        if (dma_vif.mon_cb.tvalid === 1'b1 && dma_vif.mon_cb.tready === 1'b1) begin
            if (pk_active) begin
                cg_dma_gap.sample(gap);
                if (dma_vif.mon_cb.tlast === 1'b1 && pk_tlast == -1) pk_tlast = pk_beats;
                pk_beats++;
                if (pk_beats == pk_total) begin
                    g4_tlast_e t;
                    if (pk_tlast == -1)                 t = G4_TL_NONE;
                    else if (pk_tlast == pk_total - 1)  t = G4_TL_LAST;
                    else if (pk_tlast == pk_total - 2)  t = G4_TL_EARLY;
                    else                                t = G4_TL_OTHER;
                    cg_dma_tlast.sample(t);
                    pk_active = 0;
                end
            end else begin
                if (dma_vif.mon_cb.tlast === 1'b1 && pre_tlast == -1) pre_tlast = pre_beats;
                pre_beats++;
            end
            gap = 0;
        end else if (busy && dma_vif.mon_cb.tvalid !== 1'b1)
            gap++;
    endfunction

    function void watch_links();
        bit pbusy = pb;
        // package position from delivered bytes (cleared while idle)
        if (dma_vif.mon_cb.busy !== 1'b1 && !pbusy) begin
            px_in_img  = 0;
            img_in_pkg = 0;
        end
        if (dma_vif.mon_cb.busy === 1'b1 && !pbusy) done_size = dma_vif.mon_cb.pkg_size;
        for (int k = 0; k < num_cores; k++) begin
            bit v = (pix_vif[k].mon_cb.valid === 1'b1);
            bit r = (pix_vif[k].mon_cb.ready === 1'b1);
            if (v && !r) stall_len[k]++;
            else if (stall_len[k] > 0) begin
                bit nr = 0;
                if (num_cores > 1) nr = (pix_vif[(k + 1) % num_cores].mon_cb.ready === 1'b1);
                cg_stall_g4.sample(stall_len[k], nr);
                if (stall_len[k] > stall_max[k]) stall_max[k] = stall_len[k];
                stall_len[k] = 0;
            end
            if (v && r) begin
                px_core[k]++;
                if (px_core[k] == IMG_PIXELS) begin
                    px_core[k] = 0;
                    inflight[k]++;
                end
                if (px_in_img == IMG_PIXELS - 1) begin
                    bit last = (img_in_pkg + 1 == done_size);
                    cg_route_k[k].sample(1'b1, last);
                    if (last) begin
                        cg_pkg.sample(done_size);
                        cg_limits.sample(img_in_pkg);
                    end
                    px_in_img = 0;
                    img_in_pkg++;
                end else
                    px_in_img++;
            end
        end
    endfunction

    function void watch_results();
        int unsigned n = 0;
        for (int k = 0; k < num_cores; k++) begin
            if (result_vif[k].mon_cb.valid === 1'b1 && result_vif[k].mon_cb.ready === 1'b1 && inflight[k] > 0)
                inflight[k]--;
            if (inflight[k] > 0 || px_core[k] > 0) n++;
        end
        if (n != n_par_prev) begin
            cg_parallel.sample(n, num_cores);
            n_par_prev = n;
        end
    endfunction

    //--------------------------------------------------------------------------
    function real cg_pct(int i);
        case (i)
            0: return cg_pkg.get_inst_coverage();
            1: begin real t = 0; for (int k = 0; k < num_cores; k++) t += cg_route_k[k].get_inst_coverage(); return t / num_cores; end
            2: return cg_router_fsm.get_inst_coverage();
            3: return cg_dma_gap.get_inst_coverage();
            4: return cg_dma_tlast.get_inst_coverage();
            5: return cg_stall_g4.get_inst_coverage();
            6: return cg_parallel.get_inst_coverage();
            7: begin real t = cg_reset_g4.get_inst_coverage(); for (int k = 0; k < num_cores; k++) t += cg_reset_k[k].get_inst_coverage(); return t / (num_cores + 1); end
            8: return cg_limits.get_inst_coverage();
        endcase
        return 0;
    endfunction

    function void report_phase(uvm_phase phase);
        string names [9] = '{"Package sizes     ", "Routing per core  ", "Router FSM        ",
                            "DMA beat gaps     ", "tlast position    ", "Link stalls       ",
                            "Parallel cores    ", "Reset in router   ", "Image counter     "};
        real   total = 0;
        int    cnt   = 0;
        $display("=====================================================");
        $display(" Grade 4 functional coverage (plan section 8) - this test");
        $display("-----------------------------------------------------");
        for (int i = 0; i < 9; i++) begin
            if (i == 6 && num_cores < 2) begin
                $display(" %s   n/a (1 core)", names[i]);
                continue;
            end
            $display(" %s %6.1f %%", names[i], cg_pct(i));
            total += cg_pct(i);
            cnt++;
        end
        $display("-----------------------------------------------------");
        $display(" Average of the %0d      %6.1f %%", cnt, total / cnt);
        for (int k = 0; k < num_cores; k++)
            $display("   (longest link stall, core %0d: %0d cycles)", k, stall_max[k]);
        $display("=====================================================");
    endfunction
endclass : g9_g4_coverage
