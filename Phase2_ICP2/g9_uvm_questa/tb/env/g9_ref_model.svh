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
