//------------------------------------------------------------------------------
// reset_config: active or not, and which interface to use.
//------------------------------------------------------------------------------
class reset_config extends uvm_object;
    `uvm_object_utils(reset_config)

    uvm_active_passive_enum is_active = UVM_ACTIVE;
    virtual clk_rst_if      vif;

    function new (string name = "reset_config");
        super.new(name);
    endfunction
endclass : reset_config
