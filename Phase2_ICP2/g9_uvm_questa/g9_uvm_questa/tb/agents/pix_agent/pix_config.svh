//------------------------------------------------------------------------------
// pix_config: active (grade 3, drives the core) or passive (grade 4,
// watches the router -> core link), which core, which interface.
//------------------------------------------------------------------------------
class pix_config extends uvm_object;
    `uvm_object_utils(pix_config)

    uvm_active_passive_enum is_active = UVM_ACTIVE;
    int unsigned            core_id   = 0;
    virtual pix_if          vif;

    function new (string name = "pix_config");
        super.new(name);
    endfunction
endclass : pix_config
