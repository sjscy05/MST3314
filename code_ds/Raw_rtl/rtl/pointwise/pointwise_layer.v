// =============================================================================
// Pointwise（第三层卷积）顶层
// 数据流：DW 输出（32x18x2，共 1152 点）-> Pointwise 1x1 卷积 -> 输出缓冲
// 说明：每个输出点做 32 次 MAC，输出仍为 INT8，供后级 Pooling 读取
// =============================================================================

module pointwise_layer (
    // 全局信号
    input  wire        clk,
    input  wire        rst_n,
    
    // 控制信号
    input  wire        start,            // 开始计算当前帧
    
    // 来自Depthwise输出缓冲的读接口
    input  wire [7:0]  ifmap_data,       // ifmap读数据(INT8)
    output wire        ifmap_rd_en,      // ifmap读使能
    output wire [10:0] ifmap_addr,       // 读地址 (0-1151)
    
    // 量化参数：out = saturate((acc+bias)*m0 >> n)
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,
    
    // 输出缓冲读接口(供pooling顺序读取)
    input  wire        out_rd_en,        // 输出缓冲 读使能
    input  wire [10:0] out_rd_addr,      // 输出缓冲 读地址 (0-1151)
    output wire [7:0]  out_rd_data,      // 输出数据

    // 写回流接口（用于层间在线流水）
    output wire [7:0]  out_stream_data,
    output wire        out_stream_valid,
    output wire [10:0] out_stream_addr,
    
    // 状态信号
    output wire        busy,             // 计算进行中
    output wire        frame_done        // 当前帧完成
);

// =============================================================================
// 参数定义
// =============================================================================
localparam INPUT_CHANNELS   = 32;
localparam INPUT_HEIGHT     = 18;
localparam INPUT_WIDTH      = 2;
localparam OUTPUT_CHANNELS  = 32;
localparam OUTPUT_HEIGHT    = 18;
localparam OUTPUT_WIDTH     = 2;

localparam TOTAL_OUTPUT_POINTS = OUTPUT_CHANNELS * OUTPUT_HEIGHT * OUTPUT_WIDTH; // 1152
localparam OUTPUT_POINTS_PER_CHANNEL = OUTPUT_HEIGHT * OUTPUT_WIDTH; // 36

localparam NUM_GROUPS          = 2;
localparam PES_PER_GROUP       = 32;
localparam TOTAL_PES           = NUM_GROUPS * PES_PER_GROUP; // 64

localparam INPUT_BUFFER_DEPTH  = 576; // 每组输入缓冲深度(16通道x36点)
localparam WEIGHT_ROM_DEPTH    = 32;  // 每个输出通道的权重数量(1x1x32)
localparam MAC_PER_POINT       = INPUT_CHANNELS; // 32

// =============================================================================
// 内部信号定义
// =============================================================================

// 控制信号
wire        ctrl_mac_step;
wire        ctrl_batch_start;
wire        ctrl_batch_done;
wire        ctrl_frame_done;
wire [4:0]  ctrl_global_kn;
wire [5:0]  ctrl_channel_idx;
wire [5:0]  ctrl_output_point_idx;
wire        ctrl_busy;
wire [9:0]  ctrl_load_index;
wire        ctrl_load_phase;

// 双组输入缓冲：group0/1对应32通道拆分
wire [7:0]  input_buffer_data [0:NUM_GROUPS-1][0:INPUT_BUFFER_DEPTH-1];
wire        input_buffer_wr_en;
wire [9:0]  input_buffer_wr_addr;
wire [7:0]  input_buffer_wr_data;
reg         input_buffer_wr_en_d;
reg  [9:0]  input_buffer_wr_addr_d;
reg         load_phase_d;
wire [NUM_GROUPS-1:0] input_buffer_wr_en_group;
wire        input_buffer_rd_en;
wire [9:0]  pw_input_buffer_rd_addr [0:NUM_GROUPS-1];
wire [NUM_GROUPS*INPUT_CHANNELS*8-1:0] input_buffer_rd_data_bus;

// 权重ROM总线：2组x32输出通道
wire [NUM_GROUPS*OUTPUT_CHANNELS*8-1:0] weight_rd_data_bus;
wire [4:0]  pw_weight_rd_addr [0:NUM_GROUPS-1][0:OUTPUT_CHANNELS-1];
wire        pw_weight_rd_en;
wire [5:0]  pw_point_local;

// PE阵列输出：64个PE并行，写控制器按通道/点坐标落盘
wire [TOTAL_PES*8-1:0] pe_output_data_bus;
wire [TOTAL_PES-1:0]   pe_output_valid_bus;
wire [TOTAL_PES-1:0]   pe_busy_bus;
wire [TOTAL_PES-1:0]   pe_done_bus;
wire                   pe_all_idle;

// 偏置存储器信号
wire [15:0] pw_bias_rd_data;
wire [4:0]  pw_bias_rd_addr;

// 输出缓冲信号
wire        pw_out_wr_en;
wire [10:0] pw_out_wr_addr;
wire [7:0]  pw_out_wr_data;
wire        pw_batch_written;

// =============================================================================
// 子模块例化
// =============================================================================

// 控制单元
ctrl_unit_pw u_ctrl_unit (
    .clk               (clk),
    .rst_n             (rst_n),
    .start             (start),
    .batch_written     (pw_batch_written),
    .pe_all_idle       (pe_all_idle),
    .mac_step          (ctrl_mac_step),
    .batch_start       (ctrl_batch_start),
    .batch_done        (ctrl_batch_done),
    .frame_done        (ctrl_frame_done),
    .global_kn         (ctrl_global_kn),
    .channel_idx       (ctrl_channel_idx),
    .output_point_idx  (ctrl_output_point_idx),
    .busy              (ctrl_busy),
    .ifmap_rd_en       (ifmap_rd_en),
    .ifmap_addr        (ifmap_addr),
    .load_index        (ctrl_load_index),
    .load_phase        (ctrl_load_phase)
);

// 双组输入缓冲实例
generate
genvar g;
for (g = 0; g < NUM_GROUPS; g = g + 1) begin : INPUT_BUFFER_GROUP_INST
    input_buffer_pw u_input_buffer (
        .clk         (clk),
        .rst_n       (rst_n),
        .wr_en       (input_buffer_wr_en_group[g]),
        .wr_addr     (input_buffer_wr_addr_d),
        .wr_data     (input_buffer_wr_data),
        .rd_en       (input_buffer_rd_en),
        .rd_addr     (pw_input_buffer_rd_addr[g]),
        .rd_data_bus (input_buffer_rd_data_bus[g*INPUT_CHANNELS*8+INPUT_CHANNELS*8-1:g*INPUT_CHANNELS*8]),
        .buffer_sel  (1'b0)
    );
end
endgenerate

// 逐通道权重 ROM 实例
generate
genvar wg;
for (wg = 0; wg < NUM_GROUPS; wg = wg + 1) begin : WEIGHT_ROM_GROUP_INST
    genvar ch;
    for (ch = 0; ch < OUTPUT_CHANNELS; ch = ch + 1) begin : WEIGHT_ROM_CHANNEL_INST
        weight_rom_pw #(
            .BASE_ADDR(ch * WEIGHT_ROM_DEPTH)
        ) u_weight_rom (
            .clk         (clk),
            .rst_n       (rst_n),
            .rd_en       (pw_weight_rd_en),
            .rd_addr     (pw_weight_rd_addr[wg][ch]),
            .rd_data     (weight_rd_data_bus[(wg*OUTPUT_CHANNELS+ch)*8+7:(wg*OUTPUT_CHANNELS+ch)*8])
        );
    end
end
endgenerate

// 偏置存储：按输出通道读取 INT16 bias
bias_memory_pw u_bias_memory (
    .clk         (clk),
    .rst_n       (rst_n),
    .rd_en       (1'b1),
    .rd_addr     (pw_bias_rd_addr),
    .rd_data     (pw_bias_rd_data)
);

// PE 阵列：执行 32 路 1x1 卷积 MAC 与量化
pe_array_pw u_pe_array (
    .clk              (clk),
    .rst_n            (rst_n),
    .input_buffer_data_bus (input_buffer_rd_data_bus),
    .weight_data_bus  (weight_rd_data_bus),
    .bias_data        (pw_bias_rd_data),
    .mac_step         (ctrl_mac_step),
    .batch_start      (ctrl_batch_start),
    .global_kn        (ctrl_global_kn),
    .quant_n          (quant_n),
    .quant_m0         (quant_m0),
    .output_data_bus  (pe_output_data_bus),
    .output_valid_bus (pe_output_valid_bus),
    .pe_busy_bus      (pe_busy_bus),
    .pe_done_bus      (pe_done_bus)
);

// 输出缓冲：保存 Pointwise 输出，供 Pooling 读取
output_buffer_pw u_output_buffer (
    .clk           (clk),
    .rst_n         (rst_n),
    .wr_en         (pw_out_wr_en),
    .wr_addr       (pw_out_wr_addr),
    .wr_data       (pw_out_wr_data),
    .rd_en         (out_rd_en),
    .rd_addr       (out_rd_addr),
    .rd_data       (out_rd_data)
);

// 写控制：把 PE 结果映射到线性地址 (0..1151)
output_write_ctrl_pw u_output_write_ctrl (
    .clk           (clk),
    .rst_n         (rst_n),
    .batch_start   (ctrl_batch_start),
    .pe_output_data_bus (pe_output_data_bus),
    .pe_output_valid_bus (pe_output_valid_bus),
    .channel_idx   (ctrl_channel_idx),
    .output_point_idx (ctrl_output_point_idx),
    .wr_en         (pw_out_wr_en),
    .wr_addr       (pw_out_wr_addr),
    .wr_data       (pw_out_wr_data),
    .batch_written (pw_batch_written)
);

// =============================================================================
// 信号连接
// =============================================================================
assign input_buffer_wr_en = ifmap_rd_en;
assign input_buffer_wr_addr = ctrl_load_index;
assign input_buffer_wr_data = ifmap_data;
assign input_buffer_rd_en = ctrl_mac_step || ctrl_batch_start;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        input_buffer_wr_en_d <= 1'b0;
        input_buffer_wr_addr_d <= 10'b0;
        load_phase_d <= 1'b0;
    end else begin
        // 对齐 depthwise 读口时序：写使能和写地址延后一拍，
        // 数据保持当前拍，避免跨状态尾写。
        input_buffer_wr_en_d <= input_buffer_wr_en;
        input_buffer_wr_addr_d <= input_buffer_wr_addr;
        load_phase_d <= ctrl_load_phase;
    end
end

generate
if (NUM_GROUPS > 0) begin : PW_INPUT_WR_EN_G0
    assign input_buffer_wr_en_group[0] = input_buffer_wr_en_d && (load_phase_d == 1'b0);
end
if (NUM_GROUPS > 1) begin : PW_INPUT_WR_EN_G1
    assign input_buffer_wr_en_group[1] = input_buffer_wr_en_d && (load_phase_d == 1'b1);
end
endgenerate

assign pw_weight_rd_en = ctrl_mac_step || ctrl_batch_start;
assign pw_bias_rd_addr = ctrl_channel_idx[4:0];
assign pe_all_idle = ~(|pe_busy_bus);

generate
genvar pw_in_addr_idx;
for (pw_in_addr_idx = 0; pw_in_addr_idx < NUM_GROUPS; pw_in_addr_idx = pw_in_addr_idx + 1) begin : PW_INPUT_ADDR_GEN
    // 每个输出点在输入缓冲中按 32 通道连续存放，
    // 读地址固定为 point_local*32；通道选择由 PE 内部 mac_counter 完成。
    assign pw_input_buffer_rd_addr[pw_in_addr_idx] = {pw_point_local[4:0], 5'b0};
end
endgenerate

generate
genvar pw_wg_idx;
for (pw_wg_idx = 0; pw_wg_idx < NUM_GROUPS; pw_wg_idx = pw_wg_idx + 1) begin : PW_WEIGHT_ADDR_GROUP_GEN
    genvar pw_ch_idx;
    for (pw_ch_idx = 0; pw_ch_idx < OUTPUT_CHANNELS; pw_ch_idx = pw_ch_idx + 1) begin : PW_WEIGHT_ADDR_CH_GEN
        assign pw_weight_rd_addr[pw_wg_idx][pw_ch_idx] = ctrl_global_kn;
    end
end
endgenerate

assign busy = ctrl_busy;
assign frame_done = ctrl_frame_done;
assign pw_point_local = {1'b0, ctrl_output_point_idx[5:1]};
assign out_stream_data = pw_out_wr_data;
assign out_stream_valid = pw_out_wr_en;
assign out_stream_addr = pw_out_wr_addr;

endmodule

`include "ctrl_unit_pw.v"
`include "input_buffer_pw.v"
`include "weight_rom_pw.v"
`include "bias_memory_pw.v"
`include "pe_array_pw.v"
`include "output_buffer_pw.v"
`include "output_write_ctrl_pw.v"
`include "pointwise_pe_core.v"
