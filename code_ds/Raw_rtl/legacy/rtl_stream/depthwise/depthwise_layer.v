// =============================================================================
// Depthwise 第二层顶层
// 输入：来自 Conv1 输出缓冲的一拍 32 通道并行数据 (ifmap_data)
// 计算：32 路 depthwise PE 并行，每路 3x3 (9 tap) MAC
// 输出：线性地址输出缓冲（每通道 36 点，总 1152 点）
// =============================================================================

module depthwise_layer (
    // 全局信号
    input  wire        clk,
    input  wire        rst_n,
    
    // 控制信号
    input  wire        start,            // 启动当前帧 depthwise 计算
    
    // 输入特征图读口(连接到 Conv1 输出缓冲)
    input  wire [255:0] ifmap_data,      // 32 通道并行输入数据，每通道 8bit
    output wire        ifmap_rd_en,      // 对上游输出缓冲的读使能
    output wire [12:0] ifmap_addr,       // 对上游输出缓冲的读地址(0~2559)

    // 量化参数
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,

    // depthwise 输出缓冲读口(供 testbench 或后续层读取)
    input  wire        out_rd_en,
    input  wire [10:0] out_rd_addr,
    output wire [7:0]  out_rd_data,

    // PW宽读口
    input  wire        wide_rd_en,
    input  wire [5:0]  wide_rd_point,
    output wire [255:0] wide_rd_data,

    // 状态信号
    output wire        busy,
    output wire        frame_done,

    // 层间流水线
    input  wire [3:0]  conv1_progress,   // Conv1 已完成写入的批次数
    output wire [5:0]  dw_progress       // DW 已完成处理的点数
);

// =============================================================================
// 参数定义
// =============================================================================
localparam INPUT_CHANNELS   = 32;
localparam INPUT_HEIGHT     = 20;
localparam INPUT_WIDTH      = 4;
localparam OUTPUT_CHANNELS  = 32;
localparam OUTPUT_HEIGHT    = 18;
localparam OUTPUT_WIDTH     = 2;
localparam KERNEL_HEIGHT    = 3;
localparam KERNEL_WIDTH     = 3;

localparam TOTAL_OUTPUT_POINTS = OUTPUT_CHANNELS * OUTPUT_HEIGHT * OUTPUT_WIDTH;
localparam OUTPUT_POINTS_PER_CHANNEL = OUTPUT_HEIGHT * OUTPUT_WIDTH;
localparam MAC_PER_POINT       = KERNEL_HEIGHT * KERNEL_WIDTH;
localparam WEIGHT_ROM_SIZE     = 9;
localparam NUM_WEIGHT_ROMS     = 32;

// =============================================================================
// 内部信号定义
// =============================================================================
wire        ctrl_mac_step;
wire        ctrl_batch_start;
wire        ctrl_batch_done;
wire        ctrl_frame_done;
wire [3:0]  ctrl_global_kn;
wire [4:0]  ctrl_channel_idx;
wire [5:0]  ctrl_output_point_idx;
wire        ctrl_busy;

// 32 路权重 ROM 并行读数据
wire [OUTPUT_CHANNELS*8-1:0] weight_rd_data_bus;
wire [3:0]  dw_weight_rd_addr [0:OUTPUT_CHANNELS-1];
wire        dw_weight_rd_en;

// PE 阵列输出及握手
wire [OUTPUT_CHANNELS*8-1:0] pe_output_data_bus;
wire [OUTPUT_CHANNELS-1:0]   pe_output_valid_bus;
wire [OUTPUT_CHANNELS-1:0]   pe_busy_bus;
wire [OUTPUT_CHANNELS-1:0]   pe_done_bus;
wire [5:0]                   pe_output_point_idx_aligned;

// 偏置与写回总线
wire [OUTPUT_CHANNELS*16-1:0] dw_bias_rd_data_bus;
wire [31:0]  dw_out_wr_en;
wire [351:0] dw_out_wr_addr_bus;
wire [255:0] dw_out_wr_data_bus;

// =============================================================================
// 子模块例化
// =============================================================================
// 控制器：产生 MAC 步进、输入地址和点位索引
ctrl_unit_dw u_ctrl_unit (
    .clk              (clk),
    .rst_n            (rst_n),
    .start            (start),
    .conv1_progress   (conv1_progress),
    .mac_step         (ctrl_mac_step),
    .batch_start      (ctrl_batch_start),
    .batch_done       (ctrl_batch_done),
    .frame_done       (ctrl_frame_done),
    .global_kn        (ctrl_global_kn),
    .channel_idx      (ctrl_channel_idx),
    .output_point_idx (ctrl_output_point_idx),
    .busy             (ctrl_busy),
    .ifmap_rd_en      (ifmap_rd_en),
    .ifmap_addr       (ifmap_addr),
    .points_done      (dw_progress)
);

// 32 路权重 ROM：rd_addr 由 global_kn 统一驱动，每路有不同 BASE_ADDR
generate
genvar w;
for (w = 0; w < NUM_WEIGHT_ROMS; w = w + 1) begin : WEIGHT_ROM_GROUP_INST
    weight_rom_dw #(
        .BASE_ADDR(w * WEIGHT_ROM_SIZE)
    ) u_weight_rom (
        .clk         (clk),
        .rst_n       (rst_n),
        .rd_en       (dw_weight_rd_en),
        .rd_addr     (dw_weight_rd_addr[w]),
        .rd_data     (weight_rd_data_bus[w*8+7:w*8])
    );
end
endgenerate

// 32 路偏置存储器：每个通道固定读取自己的 bias
generate
genvar b;
for (b = 0; b < OUTPUT_CHANNELS; b = b + 1) begin : DW_BIAS_GEN
    wire [15:0] bias_value;
    bias_memory_dw u_bias_memory (
        .clk         (clk),
        .rst_n       (rst_n),
        .rd_en       (1'b1),
        .rd_addr     (b[4:0]),
        .rd_data     (bias_value)
    );
    assign dw_bias_rd_data_bus[b*16 +: 16] = bias_value;
end
endgenerate

// 32 路 depthwise PE 并行计算
pe_array_dw u_pe_array (
    .clk              (clk),
    .rst_n            (rst_n),
    .ifmap_data_bus   (ifmap_data),
    .weight_data_bus  (weight_rd_data_bus),
    .bias_data_bus    (dw_bias_rd_data_bus),
    .mac_step         (ctrl_mac_step),
    .batch_start      (ctrl_batch_start),
    .global_kn        (ctrl_global_kn),
    .channel_idx      (ctrl_channel_idx),
    .output_point_idx (ctrl_output_point_idx),
    .quant_n          (quant_n),
    .quant_m0         (quant_m0),
    .output_data_bus  (pe_output_data_bus),
    .output_point_idx_aligned (pe_output_point_idx_aligned),
    .output_valid_bus (pe_output_valid_bus),
    .pe_busy_bus      (pe_busy_bus),
    .pe_done_bus      (pe_done_bus)
);

// depthwise 输出缓冲（线性地址）
output_buffer_dw u_output_buffer (
    .clk           (clk),
    .rst_n         (rst_n),
    .wr_en         (dw_out_wr_en),
    .wr_addr_bus   (dw_out_wr_addr_bus),
    .wr_data_bus   (dw_out_wr_data_bus),
    .rd_en         (out_rd_en),
    .rd_addr       (out_rd_addr),
    .rd_data       (out_rd_data),
    .wide_rd_en    (wide_rd_en),
    .wide_rd_point (wide_rd_point),
    .wide_rd_data  (wide_rd_data)
);

// 写回控制：把 output_valid 的通道写入 channel*36 + point_idx
output_write_ctrl_dw u_output_write_ctrl (
    .clk           (clk),
    .rst_n         (rst_n),
    .pe_output_data_bus (pe_output_data_bus),
    .pe_output_valid_bus (pe_output_valid_bus),
    .output_point_idx (pe_output_point_idx_aligned),
    .wr_en         (dw_out_wr_en),
    .wr_addr_bus   (dw_out_wr_addr_bus),
    .wr_data_bus   (dw_out_wr_data_bus)
);

// 权重读使能在 batch_start 和每个 mac_step 周期打开
assign dw_weight_rd_en = ctrl_mac_step || ctrl_batch_start;
generate
genvar dw_addr_idx;
for (dw_addr_idx = 0; dw_addr_idx < NUM_WEIGHT_ROMS; dw_addr_idx = dw_addr_idx + 1) begin : DW_ADDR_GEN
    assign dw_weight_rd_addr[dw_addr_idx] = ctrl_global_kn;
end
endgenerate

assign busy = ctrl_busy;
assign frame_done = ctrl_frame_done;

endmodule

`include "ctrl_unit_dw.v"
`include "weight_rom_dw.v"
`include "bias_memory_dw.v"
`include "pe_array_dw.v"
`include "output_buffer_dw.v"
`include "output_write_ctrl_dw.v"
`include "depthwise_pe_core.v"
