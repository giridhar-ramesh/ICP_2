//------------------------------------------------------------------------------
// g9_coverage_closure_test (new file, the other tests are not changed)
//
// Hits the coverage bins the first regression left empty (5 Dec):
//
//  Part A  score/winner bins: 14 images found by searching Group 7's model
//          (closure_data/*.hex, see closure_data/README.txt):
//            win0, win9            class 0 / class 9 wins
//            zero_c1 .. zero_c8    a score of exactly 0 for class 1..9
//                                  (zero_c5 also gives 0 for class 9)
//            min_c1, min_c2, min_c5  a score of -128 for class 1, 2, 5
//            sat_c5                class 5 above +127 before clamping (raw
//                                  141 -> 127): fc_layer clamp branch and
//                                  cg_plus127 (added 18 Dec)
//          A reset before each image clears fc_layer's in_reg/w_reg, so the
//          known FC bug adds nothing and the DUT should give these exact scores.
//
//  Part B  fc_out_ready low periods the other tests never make:
//            300 cycles with nothing waiting        (long_low,  no result)
//            2000 cycles with nothing waiting       (very_long, no result)
//            900 cycles starting when the image has been sent, so the
//              result (~600 cycles later) waits ~300 cycles
//                                                   (long_low,  result waiting)
//          A reset first, so the known FC bug does not change the result.
//          (Without it, mnist0 right after min_c5 gives 8 19 27 44 11 -7 -67
//          100 21 45 instead of 8 20 27 45 12 -8 -67 101 23 46, which is
//          exactly what ref/g9_ref_kb.py predicts for the bug. Run 5 Dec.)
//
//  Part C  resets at several points while the core is computing
//          (5 .. 388 cycles after the last pixel), aimed at the fc_layer FSM
//          transition the code coverage report missed.
//
//  Part D  (23 Dec) an all-zero image right before a real MNIST digit, back to
//          back: the one previous x current pair (cg_prev_cur ZERO -> MNIST)
//          the random regression never produced. Both must still be exact.
//------------------------------------------------------------------------------
class g9_coverage_closure_test extends g9_base_test;
    `uvm_component_utils(g9_coverage_closure_test)

    string closure_dir = "closure_data";
    string names[] = '{"win0", "win9",
                       "zero_c1", "zero_c2", "zero_c3", "zero_c4", "zero_c5",
                       "zero_c6", "zero_c7", "zero_c8",
                       "min_c1", "min_c2", "min_c5",
                       "sat_c5"};
    // Part C: reset this many cycles after the last pixel of mnist6
    int unsigned reset_points[] = '{5, 50, 150, 250, 330, 380, 386, 388};

    function new (string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    // Read one 784-line hex image
    function bit load_hex(string f, output image_t img);
        logic [7:0] px [IMG_PIXELS];
        $readmemh(f, px);
        if ($isunknown(px[0]) || $isunknown(px[IMG_PIXELS-1])) return 0;
        foreach (px[p]) img[p] = px[p];
        return 1;
    endfunction

    virtual task run_traffic();
        string d;
        if ($value$plusargs("CLOSURE_DIR=%s", d)) closure_dir = d;

        //---------------- Part A ----------------
        `uvm_info(get_name(), "=== Part A: images for the empty score / winner bins ===", UVM_LOW)
        foreach (names[i]) begin
            image_t img;
            string  f = $sformatf("%s/%s.hex", closure_dir, names[i]);
            if (!load_hex(f, img)) begin
                `uvm_error(get_name(), $sformatf("Could not read %s", f))
                continue;
            end
            do_reset(0, 10);
            check_ready_after_reset();
            cycles(5);
            `uvm_info(get_name(), $sformatf("Sending %s", names[i]), UVM_LOW)
            send_pixels(img, names[i]);
            wait_for_drain();
        end

        //---------------- Part B ----------------
        `uvm_info(get_name(), "=== Part B: fc_out_ready low 300 and 2000 cycles, nothing waiting ===", UVM_LOW)
        cycles(20);
        void'(start_ready(READY_LOW, 300));
        cycles(320);
        void'(start_ready(READY_LOW, 2000));
        cycles(2020);

        `uvm_info(get_name(), "=== Part B: fc_out_ready low 900 cycles while a result arrives ===", UVM_LOW)
        do_reset(0, 10);
        check_ready_after_reset();
        cycles(5);
        send_sample("mnist0");
        void'(start_ready(READY_LOW, 900));
        wait_for_drain();
        cycles(20);

        //---------------- Part C ----------------
        `uvm_info(get_name(), "=== Part C: resets while the core is computing ===", UVM_LOW)
        foreach (reset_points[i]) begin
            `uvm_info(get_name(), $sformatf("mnist6, reset %0d cycles after the last pixel", reset_points[i]), UVM_LOW)
            send_sample("mnist6");
            do_reset(reset_points[i], 10);
            check_ready_after_reset();
            cycles(20);
        end
        // a clean image at the end must still be correct
        send_sample("mnist1");
        wait_for_drain();

        //---------------- Part D ----------------
        `uvm_info(get_name(), "=== Part D: all-zero image, then MNIST samples 0 and 6, back to back ===", UVM_LOW)
        send_type(IMG_ZERO);
        send_sample("mnist0");
        send_type(IMG_ZERO);
        send_sample("mnist6");
        wait_for_drain();
    endtask

endclass : g9_coverage_closure_test
