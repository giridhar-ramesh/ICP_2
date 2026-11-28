//------------------------------------------------------------------------------
// result_item: one fc_out result, made by the result monitor only.
// Class c is in bits [8c+7:8c]; bits 127:80 are zero (Group 7 README).
//------------------------------------------------------------------------------
class result_item extends uvm_sequence_item;
    `uvm_object_utils(result_item)

    int unsigned  core_id;
    logic [127:0] raw;
    scores_t      scores;
    time          valid_time;      // first cycle fc_out_valid was high
    time          handshake_time;  // cycle the result was taken

    function new (string name = "result_item");
        super.new(name);
    endfunction

    function void unpack();
        for (int c = 0; c < NUM_CLASSES; c++) scores[c] = raw[8*c +: 8];
    endfunction

    function string convert2string();
        return $sformatf("core=%0d scores=%s-> class %0d", core_id, scores2string(scores), argmax(scores));
    endfunction
endclass : result_item
