`timescale 1ns / 1ps

module fc_layer #(
    parameter int INPUT_SIZE  = 5408,
    parameter int OUTPUT_SIZE = 10
) (
    input logic clk,
    input logic rst,

    input  logic [127:0] in_data,
    input  logic         in_valid,
    output logic         in_ready,

    output logic [127:0] out_data,
    output logic         out_valid,
    input  logic         out_ready
);

  // ---------------- MEMORY ----------------
  logic signed [7:0] input_buf[0:15];

  // 10 separate weight memories, packed with 4 bytes/weight values each written into BRAM
  // rom_style (instead of ram) since we only read from them
  (* rom_style = "block" *) logic [31:0] weights_0[INPUT_SIZE/4];
  (* rom_style = "block" *) logic [31:0] weights_1[INPUT_SIZE/4];
  (* rom_style = "block" *) logic [31:0] weights_2[INPUT_SIZE/4];
  (* rom_style = "block" *) logic [31:0] weights_3[INPUT_SIZE/4];
  (* rom_style = "block" *) logic [31:0] weights_4[INPUT_SIZE/4];
  (* rom_style = "block" *) logic [31:0] weights_5[INPUT_SIZE/4];
  (* rom_style = "block" *) logic [31:0] weights_6[INPUT_SIZE/4];
  (* rom_style = "block" *) logic [31:0] weights_7[INPUT_SIZE/4];
  (* rom_style = "block" *) logic [31:0] weights_8[INPUT_SIZE/4];
  (* rom_style = "block" *) logic [31:0] weights_9[INPUT_SIZE/4];

  logic signed [31:0] acc[0:OUTPUT_SIZE-1];
  logic signed [31:0] bias[0:OUTPUT_SIZE-1];

  localparam int CHUNKS = INPUT_SIZE / 16;

  // Per-output fixed-point multipliers (Q20)
  logic signed [31:0] M_arr  [0:OUTPUT_SIZE-1];

  logic signed [63:0] tmp64;
  logic signed [31:0] scaled;

  initial begin
    $readmemh("weights_0.txt", weights_0);
    $readmemh("weights_1.txt", weights_1);
    $readmemh("weights_2.txt", weights_2);
    $readmemh("weights_3.txt", weights_3);
    $readmemh("weights_4.txt", weights_4);
    $readmemh("weights_5.txt", weights_5);
    $readmemh("weights_6.txt", weights_6);
    $readmemh("weights_7.txt", weights_7);
    $readmemh("weights_8.txt", weights_8);
    $readmemh("weights_9.txt", weights_9);
    // $readmemh("bias_hex.txt", bias);
    // $readmemh did not read in the biases correctly. hardcoded instead
    bias[0]  = 32'sh00000143;  //  323
    bias[1]  = 32'sh0000103B;  //  4155
    bias[2]  = 32'sh00000174;  //  372
    bias[3]  = 32'shFFFFFA09;  // -1527
    bias[4]  = 32'shFFFFFE47;  // -441
    bias[5]  = 32'sh00000567;  //  1383
    bias[6]  = 32'shFFFFFEF0;  // -272
    bias[7]  = 32'sh00000516;  //  1302
    bias[8]  = 32'shFFFFF3A9;  // -3159
    bias[9]  = 32'shFFFFFDDD;  // -547

    // Changed to be Q24 to increase precision, old values commented
    M_arr[0] = 32'd3217;  //201
    M_arr[1] = 32'd3899;  //244
    M_arr[2] = 32'd3724;  //233
    M_arr[3] = 32'd3373;  //211
    M_arr[4] = 32'd4576;  //286
    M_arr[5] = 32'd4397;  //275
    M_arr[6] = 32'd3852;  //241
    M_arr[7] = 32'd3553;  //222
    M_arr[8] = 32'd3982;  //249
    M_arr[9] = 32'd4146;  //259

    // TFlite model quantization (from netron)
    //0: 0.00470871152356267 * q
    //1: 0.005706245545297861 * q
    //2: 0.005450915545225143 * q
    //3: 0.004933953285217285 * q
    //4: 0.006697079632431269 * q
    //5: 0.006435996387153864 * q
    //6: 0.005630005616694689 * q
    //7: 0.005195540376007557 * q
    //8: 0.005825948901474476 * q
    //9: 0.00606521125882864 * q

  end

  typedef enum logic [1:0] {
    IDLE,
    WAIT_INPUT,
    COMPUTE,
    DONE
  } state_t;
  state_t state;

  int chunk_count;  // which 16-byte chunk of the input we are on
  int k;  // index within current chunk (0..15)

  // Pipelined read regs (helps DSP inference + timing)
  logic signed [8:0] in_reg[0:3];
  logic signed [7:0] w_reg[0:OUTPUT_SIZE-1][0:3];
  logic signed [31:0] prod_acc[0:OUTPUT_SIZE-1];
  logic mac_valid;    // set on the read cycle (stage 0)
  logic mac_valid_d;  // FIX B-01 (Group 9, 18 Dec): one cycle later, when prod_acc
                      // holds the product of that read (stage 2 may add it)
  logic [1:0] drain_count;

  assign in_ready = (state == WAIT_INPUT);

  function automatic logic signed [7:0] clamp8(input logic signed [31:0] v);
    if (v > 127) return 127;
    else if (v < -128) return -128;
    else return v[7:0];
  endfunction

  always_ff @(posedge clk) begin
    if (rst) begin
      state       <= IDLE;
      out_valid   <= 0;
      chunk_count <= 0;
      k           <= 0;
      mac_valid   <= 0;
      mac_valid_d <= 0;
      drain_count <= 0;

      in_reg[0]   <= 0;
      in_reg[1]   <= 0;
      in_reg[2]   <= 0;
      in_reg[3]   <= 0;

      for (int i = 0; i < OUTPUT_SIZE; i++) begin
        for (int j = 0; j < 4; j++) begin
          w_reg[i][j] <= 0;
        end
      end

      for (int i = 0; i < OUTPUT_SIZE; i++) acc[i] <= 0;

    end else begin

      // ---- pipeline stage 1: multiply ----
      for (int n = 0; n < OUTPUT_SIZE; n++) begin
        //prod[n] <= in_reg * w_reg[n];
        prod_acc[n] <=
                    in_reg[0] * w_reg[n][0] +
                    in_reg[1] * w_reg[n][1] +
                    in_reg[2] * w_reg[n][2] +
                    in_reg[3] * w_reg[n][3];
      end

      // ---- pipeline stage 2: accumulate when product is valid ----
      // FIX B-01: prod_acc gets the product of a read one cycle after the read,
      // so the add must wait one more cycle. Adding on mac_valid (as before)
      // added the product of the PREVIOUS read: every image started with the
      // last product of the image before it.
      mac_valid_d <= mac_valid;
      if (mac_valid_d) begin
        for (int n = 0; n < OUTPUT_SIZE; n++)
        //acc[n] <= acc[n] + prod[n];
        acc[n] <= acc[n] + prod_acc[n];
      end

      // default: no new product this cycle
      mac_valid <= 0;

      case (state)

        // ---------------- IDLE ----------------
        IDLE: begin
          out_valid <= 0;

          if (in_valid) begin
            for (int j = 0; j < OUTPUT_SIZE; j++) acc[j] <= bias[j];

            chunk_count <= 0;
            k           <= 0;
            state       <= WAIT_INPUT;
          end
        end

        // ---------------- WAIT FOR INPUT ----------------
        WAIT_INPUT: begin
          if (in_valid) begin
            for (int i = 0; i < 16; i++) input_buf[i] <= in_data[i*8+:8];

            k     <= 0;
            state <= COMPUTE;
          end
        end

        // ---------------- COMPUTE ----------------
        // One input per cycle, MAC into all 10 accumulators in parallel.
        // 16 cycles per chunk, then load next chunk.
        COMPUTE: begin
          int weight_addr;
          weight_addr = chunk_count * 16 + k;

          // stage 0: read input + all 10 weights
          in_reg[0] <= $signed(input_buf[k+0]) + 9'sd128;
          in_reg[1] <= $signed(input_buf[k+1]) + 9'sd128;
          in_reg[2] <= $signed(input_buf[k+2]) + 9'sd128;
          in_reg[3] <= $signed(input_buf[k+3]) + 9'sd128;

          for (int n = 0; n < 4; n++) begin
            w_reg[0][n] <= weights_0[weight_addr>>2][n*8+:8];
          end
          for (int n = 0; n < 4; n++) begin
            w_reg[1][n] <= weights_1[weight_addr>>2][n*8+:8];
          end
          for (int n = 0; n < 4; n++) begin
            w_reg[2][n] <= weights_2[weight_addr>>2][n*8+:8];
          end
          for (int n = 0; n < 4; n++) begin
            w_reg[3][n] <= weights_3[weight_addr>>2][n*8+:8];
          end
          for (int n = 0; n < 4; n++) begin
            w_reg[4][n] <= weights_4[weight_addr>>2][n*8+:8];
          end
          for (int n = 0; n < 4; n++) begin
            w_reg[5][n] <= weights_5[weight_addr>>2][n*8+:8];
          end
          for (int n = 0; n < 4; n++) begin
            w_reg[6][n] <= weights_6[weight_addr>>2][n*8+:8];
          end
          for (int n = 0; n < 4; n++) begin
            w_reg[7][n] <= weights_7[weight_addr>>2][n*8+:8];
          end
          for (int n = 0; n < 4; n++) begin
            w_reg[8][n] <= weights_8[weight_addr>>2][n*8+:8];
          end
          for (int n = 0; n < 4; n++) begin
            w_reg[9][n] <= weights_9[weight_addr>>2][n*8+:8];
          end


          mac_valid <= 1;  // a product will be valid 2 cycles after this read


          if (k >= 12) begin
            k           <= 0;
            chunk_count <= chunk_count + 1;

            if (chunk_count + 1 >= CHUNKS) begin
              drain_count <= 0;  // When all chunks are done, reset to 0 (works as a done-flag)
              state <= DONE;
            end else begin
              state <= WAIT_INPUT;
            end
          end else begin
            k <= k + 4;
          end
        end

        // ---------------- DONE ----------------
        // Wait a couple of cycles for pipeline to drain, then quantize and output.
        DONE: begin
          if (drain_count < 2) begin     // dont fill tdata untill all MAC's are computed (2 cycles behind)
            // FIX B-01: no extra mac_valid here any more. It used to add the
            // last product, which the early add had skipped. With mac_valid_d
            // the last read is added two cycles after it, inside these two
            // drain cycles, so acc is complete when we quantize.
            drain_count <= drain_count + 1;
          end else if (!out_valid) begin  // first cycle after two draincycles
            for (
                int j = 0; j < OUTPUT_SIZE; j++
            ) begin  // Fill tdata with accumulated data and set tvalid to 1

              //Q24 Multiply, updated from previous Q20
              tmp64  = acc[j] * M_arr[j];
              scaled = tmp64 >>> 24;
              // Banker's rounding (round-half-to-even): matches np.round() in the reference model
              if (tmp64[23] && (|tmp64[22:0] || scaled[0])) scaled = scaled + 32'sd1;

              out_data[j*8+:8] <= clamp8(scaled + 8'sd51);
            end
            out_data[127:80] <= 0;
            out_valid    <= 1;

          end else if (out_ready) begin     // After one cycle of tvalid high wait for tready and then reset
            out_valid <= 0;
            state     <= IDLE;
          end
        end

      endcase
    end
  end

endmodule
