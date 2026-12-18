//------------------------------------------------------------------------------
// g9_probe_if / g9_probe  (constrained-random round 1, 18 Dec)
//
// Read-only window into Group 7's core for the random tests:
//   - FSM states (conv_ctrl, fc_layer)
//   - input pixel address and the three FIFO fill levels
//   - valid/ready of the result port and of the links L6 and L7
//
// g9_probe is bound into cnn_integration_top (see tb_top_cr.sv). It copies the
// signals into a g9_probe_if; tb_top_cr puts that interface in the UVM config
// db as "probe_vif" before run_test. Tests only read it; nothing drives the
// DUT through it.
//
// This is the only file that names Group 7's internal signals. When their RTL
// changes (for example after the B-01 fix), only the bind in tb_top_cr.sv and
// this file need updating.
//------------------------------------------------------------------------------
`timescale 1ns/1ps

interface g9_probe_if (input logic clk, input logic rst_n);
    logic        conv_state;       // conv_ctrl: 0 = S_IDLE, 1 = S_ROUND1
    logic [1:0]  fc_state;         // fc_layer : 0 IDLE, 1 WAIT_INPUT, 2 COMPUTE, 3 DONE
    logic [15:0] in_addr;          // input_interface address of the next pixel (0..783)
    logic [15:0] in_fifo_count;    // input_interface FIFO, depth 4
    logic [15:0] mp_fifo_count;    // maxpool output FIFO, depth 8 (stalls at 6)
    logic [15:0] flat_fifo_count;  // flatten FIFO, depth FLATTEN_FIFO_DEPTH
    logic        res_valid, res_ready;   // fc_out_valid / fc_out_ready
    logic        l6_valid,  l6_ready;    // conv_top -> maxpool2x2
    logic        l7_valid,  l7_ready;    // maxpool2x2 -> flatten

    // Values as they were just before the clock edge (same as the monitors)
    clocking mon_cb @(posedge clk);
        default input #1step;
        input rst_n, conv_state, fc_state, in_addr, in_fifo_count, mp_fifo_count,
              flat_fifo_count, res_valid, res_ready, l6_valid, l6_ready, l7_valid, l7_ready;
    endclocking
endinterface : g9_probe_if


module g9_probe (
    input logic        clk,
    input logic        rst_n,
    input logic        conv_state,
    input logic [1:0]  fc_state,
    input logic [15:0] in_addr,
    input logic [15:0] in_fifo_count,
    input logic [15:0] mp_fifo_count,
    input logic [15:0] flat_fifo_count,
    input logic        res_valid,
    input logic        res_ready,
    input logic        l6_valid,
    input logic        l6_ready,
    input logic        l7_valid,
    input logic        l7_ready
);
    g9_probe_if i_probe_if (.clk(clk), .rst_n(rst_n));

    assign i_probe_if.conv_state      = conv_state;
    assign i_probe_if.fc_state        = fc_state;
    assign i_probe_if.in_addr         = in_addr;
    assign i_probe_if.in_fifo_count   = in_fifo_count;
    assign i_probe_if.mp_fifo_count   = mp_fifo_count;
    assign i_probe_if.flat_fifo_count = flat_fifo_count;
    assign i_probe_if.res_valid       = res_valid;
    assign i_probe_if.res_ready       = res_ready;
    assign i_probe_if.l6_valid        = l6_valid;
    assign i_probe_if.l6_ready        = l6_ready;
    assign i_probe_if.l7_valid        = l7_valid;
    assign i_probe_if.l7_ready        = l7_ready;
endmodule : g9_probe
