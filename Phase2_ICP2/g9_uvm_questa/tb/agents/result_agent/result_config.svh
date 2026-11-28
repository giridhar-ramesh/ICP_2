//------------------------------------------------------------------------------
// result_config: active (drives fc_out_ready) or not, which core, which interface.
//------------------------------------------------------------------------------
class result_config extends uvm_object;
    `uvm_object_utils(result_config)

    uvm_active_passive_enum is_active = UVM_ACTIVE;
    int unsigned            core_id   = 0;
    virtual result_if       vif;

    function new (string name = "result_config");
        super.new(name);
    endfunction
endclass : result_config
