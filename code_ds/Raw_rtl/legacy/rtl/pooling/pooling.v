// =============================================================================
// 2x2 Max-Pooling
// 输入：Pointwise 顺序流 (32x18x2 = 1152)
// 输出：池化后顺序流 (32x9x1 = 288)
// 说明：每 4 个输入样本形成一个窗口，输出 max(0, x0, x1, x2, x3)
// =============================================================================

module pooling (
    // 全局信号
    input  wire        clk,
    input  wire        rst_n,

    // Pointwise顺序输入流
    input  wire [7:0]  in_data,
    input  wire        in_valid,
    input  wire [10:0] in_stream_addr,
    output reg  [10:0] in_addr,

    // 池化后的顺序写口(写入flatten输入)
    output reg  [7:0]  out_data,
    output reg         out_wr_en,
    output reg  [8:0]  out_addr,

    // 状态信号
    output reg         done
);

localparam CHANNELS = 32;
localparam HEIGHT   = 18;
localparam WIDTH    = 2;
localparam POOL_H   = 9;
localparam POOL_W   = 1;
localparam TOTAL_INPUT = CHANNELS * HEIGHT * WIDTH;
localparam TOTAL_OUTPUT = CHANNELS * POOL_H * POOL_W;

reg [10:0] input_counter;
reg [8:0]  emit_counter;
reg        emit_active;
reg [7:0]  pool_window_max [0:TOTAL_OUTPUT-1];
reg [1:0]  pool_window_cnt [0:TOTAL_OUTPUT-1];
reg [7:0]  relu_in;
reg [7:0]  max_candidate;
integer ch;
reg [5:0]  ch_idx;
reg [5:0]  point_idx;
reg [3:0]  pool_row_idx;
reg [8:0]  window_idx;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        input_counter <= 11'b0;
        emit_counter <= 9'b0;
        emit_active <= 1'b0;
        out_data <= 8'b0;
        out_wr_en <= 1'b0;
        out_addr <= 9'b0;
        done <= 1'b0;
        in_addr <= 11'b0;
        for (ch = 0; ch < TOTAL_OUTPUT; ch = ch + 1) begin
            pool_window_max[ch] <= 8'b0;
            pool_window_cnt[ch] <= 2'b0;
        end
    end else begin
        out_wr_en <= 1'b0;
        done <= 1'b0;

        if (emit_active) begin
            out_data <= pool_window_max[emit_counter];
            out_wr_en <= 1'b1;
            out_addr <= emit_counter;

            if (emit_counter == TOTAL_OUTPUT - 1) begin
                emit_counter <= 9'b0;
                emit_active <= 1'b0;
                done <= 1'b1;
                input_counter <= 11'b0;
                for (ch = 0; ch < TOTAL_OUTPUT; ch = ch + 1) begin
                    pool_window_max[ch] <= 8'b0;
                    pool_window_cnt[ch] <= 2'b0;
                end
            end else begin
                emit_counter <= emit_counter + 1'b1;
            end
        end else if (in_valid) begin
            // Pointwise 地址: channel*36 + point(0..35)。
            // 池化窗口索引: channel*9 + floor(point/4)。
            in_addr <= in_stream_addr;
            ch_idx = in_stream_addr / 11'd36;
            point_idx = in_stream_addr - ch_idx * 6'd36;
            pool_row_idx = point_idx[5:2];
            window_idx = ch_idx * POOL_H + pool_row_idx;

            relu_in = ($signed(in_data) > 0) ? in_data : 8'b0;

            if (pool_window_cnt[window_idx] == 2'b00) begin
                max_candidate = relu_in;
            end else if ($signed(relu_in) > $signed(pool_window_max[window_idx])) begin
                max_candidate = relu_in;
            end else begin
                max_candidate = pool_window_max[window_idx];
            end

            pool_window_max[window_idx] <= max_candidate;

            if (pool_window_cnt[window_idx] == 2'b11) begin
                pool_window_cnt[window_idx] <= 2'b00;
            end else begin
                pool_window_cnt[window_idx] <= pool_window_cnt[window_idx] + 1'b1;
            end

            if (input_counter == TOTAL_INPUT - 1) begin
                emit_active <= 1'b1;
                emit_counter <= 9'b0;
            end
            input_counter <= input_counter + 1'b1;
        end
    end
end

endmodule
