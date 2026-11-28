//------------------------------------------------------------------------------
// STAND-IN for Group 7's cnn_integration_top. NOT their design.
//
// Only here so the testbench can compile and run before we have their RTL.
// It takes 784 pixels, waits 391 cycles (their quoted latency), then offers
// a made-up 128-bit result until fc_out_ready. The scores mean nothing.
// Run with:  DUT=stub ./run.sh
//------------------------------------------------------------------------------
module cnn_integration_top #(parameter int FLATTEN_FIFO_DEPTH = 128) (
    input  logic         clk,
    input  logic         rst_n,
    input  logic [7:0]   s_axis_tdata,
    input  logic         s_axis_tvalid,
    output logic         s_axis_tready,
    output logic [127:0] fc_out_data,
    output logic         fc_out_valid,
    input  logic         fc_out_ready
);
    typedef enum logic [1:0] {IN, WORK, OUT} state_t;
    state_t      state;
    logic [9:0]  pix_cnt;
    logic [8:0]  wait_cnt;
    logic [15:0] sum;

    assign s_axis_tready = (state == IN);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state        <= IN;
            pix_cnt      <= '0;
            wait_cnt     <= '0;
            sum          <= '0;
            fc_out_valid <= 1'b0;
            fc_out_data  <= '0;
        end else begin
            case (state)
                IN: if (s_axis_tvalid) begin
                    sum <= sum + s_axis_tdata;
                    if (pix_cnt == 783) begin
                        pix_cnt  <= '0;
                        wait_cnt <= '0;
                        state    <= WORK;
                    end else pix_cnt <= pix_cnt + 1;
                end
                WORK: if (wait_cnt == 390) begin
                    for (int c = 0; c < 10; c++) fc_out_data[8*c +: 8] <= sum[7:0] + c;
                    fc_out_valid <= 1'b1;
                    state        <= OUT;
                end else wait_cnt <= wait_cnt + 1;
                OUT: if (fc_out_ready) begin
                    fc_out_valid <= 1'b0;
                    sum          <= '0;
                    state        <= IN;
                end
            endcase
        end
    end
endmodule
