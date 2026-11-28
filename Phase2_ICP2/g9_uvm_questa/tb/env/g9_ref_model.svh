//------------------------------------------------------------------------------
// g9_ref_model
//
// What the scoreboard asks for the expected scores of an image.
// predict() returns 1 and fills 's' if it knows the answer, 0 if not.
//
// Step 2 uses g9_known_answer_model: Group 7's sample images (0, 1, 6) and
// their expected 128-bit results, read from their data folder.
// Step 3 adds a model that runs Group 7's fixed_point_model.py, so any
// image gets an answer.
//------------------------------------------------------------------------------
virtual class g9_ref_model extends uvm_object;
    function new (string name = "g9_ref_model");
        super.new(name);
    endfunction
    pure virtual function bit predict(image_t img, output scores_t s);
endclass : g9_ref_model


class g9_known_answer_model extends g9_ref_model;
    `uvm_object_utils(g9_known_answer_model)

    image_t  imgs  [$];
    scores_t exp   [$];
    string   names [$];

    function new (string name = "g9_known_answer_model");
        super.new(name);
    endfunction

    // Load one sample: <dir>/mnist_sample<n>_input_u8.hex and
    // <dir>/mnist_sample<n>_expected_fc_rtl_packed128.hex
    function bit load_sample(string dir, int n);
        logic [7:0]   px  [IMG_PIXELS];
        logic [127:0] res [1];
        image_t       img;
        scores_t      s;
        string in_f  = $sformatf("%s/mnist_sample%0d_input_u8.hex", dir, n);
        string exp_f = $sformatf("%s/mnist_sample%0d_expected_fc_rtl_packed128.hex", dir, n);
        $readmemh(in_f,  px);
        $readmemh(exp_f, res);
        if ($isunknown(px[0]) || $isunknown(px[IMG_PIXELS-1]) || $isunknown(res[0])) begin
            `uvm_warning(get_name(), $sformatf("Could not read sample %0d from %s", n, dir))
            return 0;
        end
        foreach (px[p]) img[p] = px[p];
        for (int c = 0; c < NUM_CLASSES; c++) s[c] = res[0][8*c +: 8];
        imgs.push_back(img);
        exp.push_back(s);
        names.push_back($sformatf("mnist%0d", n));
        `uvm_info(get_name(), $sformatf("Loaded mnist%0d: expected %s-> class %0d",
                                        n, scores2string(s), argmax(s)), UVM_LOW)
        return 1;
    endfunction

    // Fetch a loaded sample's image by name (for the tests)
    function bit get_image(string nm, output image_t img);
        foreach (names[i]) if (names[i] == nm) begin
            img = imgs[i];
            return 1;
        end
        return 0;
    endfunction

    virtual function bit predict(image_t img, output scores_t s);
        foreach (imgs[i]) if (imgs[i] == img) begin
            s = exp[i];
            return 1;
        end
        return 0;
    endfunction
endclass : g9_known_answer_model


//------------------------------------------------------------------------------
// g9_python_model (step 3)
//
// Asks Group 7's fixed-point model (dut/Behavioral_model/fixed_point_model.py)
// for the expected scores of any image:
//   1. writes the 784 pixels to in_file, one two-digit hex value per line
//   2. runs  <python> ref/g9_ref.py --in <in_file> --out <out_file> --root dut
//   3. reads the ten scores back from out_file
// The python command can be changed with +PYTHON=<cmd> (default "python";
// on Linux use +PYTHON=python3).
//------------------------------------------------------------------------------
class g9_python_model extends g9_ref_model;
    `uvm_object_utils(g9_python_model)

    string       python   = "python";
    string       script   = "ref/g9_ref.py";
    string       root     = "dut";
    string       in_file  = "g9_ref_in.hex";
    string       out_file = "g9_ref_out.txt";
    // Full path of the simulation folder, from run.do (+RUNDIR=...). Python is
    // given full paths because on Windows $system() goes through cmd.exe,
    // which cannot use a network (\\server\share) folder as its current folder.
    string       rundir   = "";
    int unsigned n_calls, n_fail;

    function new (string name = "g9_python_model");
        string p;
        super.new(name);
        if ($value$plusargs("PYTHON=%s", p)) python = p;
        if ($value$plusargs("RUNDIR=%s", p)) rundir = p;
    endfunction

    // Path as Python should see it
    function string full(string f);
        return (rundir == "") ? f : {rundir, "/", f};
    endfunction

    virtual function bit predict(image_t img, output scores_t s);
        int fd, rc, v;
        string cmd;
        n_calls++;

        // 1. image -> hex file
        fd = $fopen(in_file, "w");
        if (fd == 0) begin
            `uvm_warning(get_name(), $sformatf("Cannot write %s", in_file))
            n_fail++;
            return 0;
        end
        foreach (img[p]) $fdisplay(fd, "%02h", img[p]);
        $fclose(fd);

        // 2. run the Python model (remove the old answer first)
        fd = $fopen(out_file, "w");
        if (fd != 0) $fclose(fd);
        cmd = $sformatf("%s \"%s\" --in \"%s\" --out \"%s\" --root \"%s\"",
                        python, full(script), full(in_file), full(out_file), full(root));
        rc  = $system(cmd);
        if (rc != 0) begin
            `uvm_warning(get_name(), $sformatf("Python model failed (exit %0d): %s", rc, cmd))
            n_fail++;
            return 0;
        end

        // 3. read the ten scores
        fd = $fopen(out_file, "r");
        if (fd == 0) begin
            `uvm_warning(get_name(), $sformatf("No answer file %s from: %s", out_file, cmd))
            n_fail++;
            return 0;
        end
        for (int c = 0; c < NUM_CLASSES; c++) begin
            if ($fscanf(fd, "%d", v) != 1) begin
                `uvm_warning(get_name(), $sformatf("Could not read score %0d from %s", c, out_file))
                $fclose(fd);
                n_fail++;
                return 0;
            end
            s[c] = v;
        end
        $fclose(fd);
        `uvm_info(get_name(), $sformatf("Python model: %s-> class %0d", scores2string(s), argmax(s)), UVM_HIGH)
        return 1;
    endfunction
endclass : g9_python_model
