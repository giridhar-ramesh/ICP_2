//------------------------------------------------------------------------------
// dma_config: active/passive and the interface for the DMA agent
//------------------------------------------------------------------------------
class dma_config extends uvm_object;
    `uvm_object_utils(dma_config)

    uvm_active_passive_enum is_active = UVM_ACTIVE;
    virtual dma_if          vif;

    function new (string name = "dma_config");
        super.new(name);
    endfunction
endclass : dma_config
