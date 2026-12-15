//------------------------------------------------------------------------------
// g9_in_sva: quant_adapter checker, bound to quant_adapter
//
//   K-03a  Bug guard (kb)   concurrent
//          img_done leaves quant_adapter exactly with address 783: never with
//          another address, and never missing on pixel 783.
//          input_interface raises img_done one cycle after pixel 783 is read,
//          so quant_adapter latches it with the next pixel (address 0 of the
//          next image) or, when the core is busy that cycle, misses it. In the
//          full core it is missed every time (Verilator, 13 Dec). Nothing
//          downstream uses img_done today.
//------------------------------------------------------------------------------
`include "g9_sva_defs.svh"

module g9_in_sva (
    input logic       clk,
    input logic       rst_n,
    input logic       out_valid,
    input logic       out_ready,
    input logic       out_img_done,
    input logic [9:0] out_addr
);
    bit kb_mode;
    initial kb_mode = $test$plusargs("G9_KB_SVA");

    wire hs = out_valid && out_ready;

    kb_quant_imgdone : assert property (@(posedge clk) disable iff (!rst_n)
        hs |-> out_img_done == (out_addr == 10'd783))
        else `G9_KB_FAIL($sformatf("K-03a: pixel address %0d left quant_adapter with img_done = %0b", out_addr, out_img_done));

    c_last_pixel  : cover property (@(posedge clk) disable iff (!rst_n) hs && out_addr == 10'd783);
    c_imgdone_out : cover property (@(posedge clk) disable iff (!rst_n) hs && out_img_done);
endmodule : g9_in_sva
