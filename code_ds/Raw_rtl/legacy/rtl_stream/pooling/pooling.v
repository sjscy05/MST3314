// =============================================================================
// 2x2 Max-Pooling (Wide Interface)
// Input: PW wide stream (32 channels × 36 spatial points = 1152 values)
// Output: wide stream (32 channels × 9 pool windows = 288 values)
// Each cycle processes all 32 channels for one spatial point.
// =============================================================================
module pooling (
    input  wire        clk,
    input  wire        rst_n,
    // Wide input from PW stream
    input  wire [255:0] in_data_wide,
    input  wire        in_valid,
    input  wire [5:0]  in_point_idx,
    // Wide output to flatten
    output reg  [255:0] out_data_wide,
    output reg         out_wr_en,
    output reg  [3:0]  out_pool_idx,
    // Status
    output reg         done
);

localparam CHANNELS    = 32;
localparam TOTAL_INPUT = 36;

// 32 channels × 9 windows max registers
reg [7:0] pool_max [0:287];
reg [5:0] input_counter;
integer ch;

// 18×2 grid → 9 pool windows (2×2 pooling, stride 2)
// DW output: point_counter/2 = row (0-17), point_counter%2 = col (0-1)
// Window k covers rows [2k, 2k+1] × cols [0, 1] = points [4k, 4k+3]
wire [3:0] window_idx    = in_point_idx[5:2];
wire [1:0] pos_in_window = in_point_idx[1:0];

reg [7:0] raw_val;
reg [7:0] relu_val;
reg [7:0] cur_max;
reg [7:0] new_max;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        input_counter <= 6'b0;
        out_wr_en     <= 1'b0;
        out_data_wide <= 256'b0;
        out_pool_idx  <= 4'b0;
        done          <= 1'b0;
        for (ch = 0; ch < 288; ch = ch + 1)
            pool_max[ch] <= 8'b0;
    end else begin
        out_wr_en <= 1'b0;
        done      <= 1'b0;

        if (in_valid) begin
            for (ch = 0; ch < CHANNELS; ch = ch + 1) begin
                raw_val  = in_data_wide[ch*8 +: 8];
                relu_val = ($signed(raw_val) > 0) ? raw_val : 8'b0;
                cur_max  = pool_max[ch * 9 + window_idx];

                if (pos_in_window == 2'b00)
                    new_max = relu_val;
                else if ($signed(relu_val) > $signed(cur_max))
                    new_max = relu_val;
                else
                    new_max = cur_max;

                pool_max[ch * 9 + window_idx] <= new_max;

                if (pos_in_window == 2'b11)
                    out_data_wide[ch*8 +: 8] <= new_max;
            end

            if (pos_in_window == 2'b11) begin
                out_wr_en    <= 1'b1;
                out_pool_idx <= window_idx;
            end

            if (input_counter == TOTAL_INPUT - 1) begin
                done          <= 1'b1;
                input_counter <= 6'b0;
                for (ch = 0; ch < 288; ch = ch + 1)
                    pool_max[ch] <= 8'b0;
            end else begin
                input_counter <= input_counter + 1'b1;
            end
        end
    end
end

endmodule
