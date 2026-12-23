`timescale 1ns/1ps
//------------------------------------------------------------------------------
// dma_if (grade 4)
//
// The 32-bit DMA stream into router_input_multi, plus the two side signals the
// bench needs: pkg_size_in (driven as a pin, there is no AXI-Lite in the
// grade 4 DUT) and busy (read only).
// The DMA agent drives tdata/tvalid/tlast/pkg_size; the router drives tready.
//------------------------------------------------------------------------------
interface dma_if (input logic clk, input logic rst_n);
    logic [31:0] tdata;
    logic        tvalid;
    logic        tready;
    logic        tlast;
    logic [10:0] pkg_size;   // PKG_SIZE_W = $clog2(1024 + 1) = 11
    logic        busy;

    clocking drv_cb @(posedge clk);
        default input #1step output #1;
        output tdata, tvalid, tlast, pkg_size;
        input  tready, busy, rst_n;
    endclocking

    clocking mon_cb @(posedge clk);
        default input #1step;
        input tdata, tvalid, tready, tlast, pkg_size, busy, rst_n;
    endclocking
endinterface : dma_if
