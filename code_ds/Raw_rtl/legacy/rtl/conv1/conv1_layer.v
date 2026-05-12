module conv1_layer (
    // 全局信号
    input  wire        clk,
    input  wire        rst_n,
    
    // 控制信号
    input  wire        start,            // 开始计算当前帧
    
    // 输入特征图写口（仅用于向输入缓冲写入工作集）
    input  wire [7:0]  ifmap_data,       // 输入数据
    input  wire        ifmap_wr_en,      // 输入缓冲 写使能
    input  wire [2:0]  ifmap_group_sel,  // 8组输入缓冲选择
    input  wire [8:0]  ifmap_addr,       // 输入缓冲 写地址 (0-299)
    
    // 量化参数
    input  wire [4:0]  quant_n,          // 量化右移位数 n
    input  wire [15:0] quant_m0,         // 量化乘数 M0
    
    // 输出缓冲读口（按点位一次读出32通道）
    input  wire        out_rd_en,        // 输出缓冲 读使能
    input  wire [12:0] out_rd_addr,      // 输出缓冲 读地址 (0-2559)
    output wire [255:0]  out_rd_data,    // 32通道并行输出数据
    
    // 状态信号
    output wire        busy,             // 计算进行中
    output wire        frame_done        // 当前帧完成
);

// =============================================================================
// 参数定义
// =============================================================================
localparam INPUT_CHANNELS   = 1;
localparam INPUT_HEIGHT     = 30;
localparam INPUT_WIDTH      = 10;
localparam OUTPUT_CHANNELS  = 32;
localparam OUTPUT_HEIGHT    = 20;
localparam OUTPUT_WIDTH     = 4;
localparam KERNEL_HEIGHT    = 11;
localparam KERNEL_WIDTH     = 7;

localparam TOTAL_OUTPUT_POINTS = OUTPUT_CHANNELS * OUTPUT_HEIGHT * OUTPUT_WIDTH; // 2560
localparam POINTS_PER_BATCH    = 256;
localparam NUM_BATCHES         = TOTAL_OUTPUT_POINTS / POINTS_PER_BATCH; // 10

localparam MAC_PER_POINT       = KERNEL_HEIGHT * KERNEL_WIDTH; // 77
localparam CYCLES_PER_BATCH    = MAC_PER_POINT + 1; // 每批次时长：77拍MAC + 1拍后处理

localparam CHANNELS            = 32;
localparam DATA_GROUP          = 8;
localparam TOTAL_PES           = CHANNELS * DATA_GROUP; // 256

localparam INPUT_BUFFER_DEPTH  = 140; // 每组数据缓冲20x7=140B
localparam WEIGHT_ROM_DEPTH    = 77;  // 每个输出通道的卷积核权重数量

// =============================================================================
// 内部信号定义
// =============================================================================

// 控制信号
wire        ctrl_mac_step;
wire        ctrl_batch_start;
wire        ctrl_frame_done;
wire [6:0]  ctrl_global_kn;
wire [6:0]  ctrl_batch_count;
wire        ctrl_busy;

// 输入缓冲信号
wire [7:0]  ifmap_rd_data [0:DATA_GROUP-1];
wire [DATA_GROUP*8-1:0] ifmap_rd_data_bus;
wire [8:0]  ifmap_rd_addr [0:DATA_GROUP-1];
wire        ifmap_rd_en;

// 权重读口：32个通道各自独立读取
wire [7:0]  weight_rd_data [0:CHANNELS-1];
wire [CHANNELS*8-1:0] weight_rd_data_bus;
wire [6:0]  weight_rd_addr [0:CHANNELS-1];
wire        weight_rd_en;

// PE阵列输出总线（256个PE）
wire [TOTAL_PES*8-1:0] pe_output_data_bus;
wire [TOTAL_PES-1:0] pe_output_valid_bus;
wire [TOTAL_PES-1:0] pe_busy_bus;
wire [TOTAL_PES-1:0] pe_done_bus;

// 偏置存储器信号
wire [511:0] bias_rd_data_bus;

// 输出缓冲信号
wire [31:0]  out_wr_en;
wire [415:0] out_wr_addr_bus;
wire [255:0] out_wr_data_bus;
wire [31:0]  out_rd_en_bus;
wire [415:0] out_rd_addr_bus;
wire [255:0] out_rd_data_bus;
wire        out_write_busy;

// 输入双缓冲控制与帧完成保持
reg         ifmap_buffer_sel;
reg         ifmap_frame_wr_done_d;
reg [6:0]   batch_count_for_write;
wire        ifmap_frame_wr_done;
wire [6:0]  batch_base_point;
wire [4:0]  batch_base_row;
wire [1:0]  batch_base_col;
wire [3:0]  kernel_row;
wire [2:0]  kernel_col;
reg         frame_done_hold;

// =============================================================================
// 子模块例化
// =============================================================================

// 控制单元
ctrl_unit u_ctrl_unit (
    .clk           (clk),
    .rst_n         (rst_n),
    .start         (start),
    .mac_step      (ctrl_mac_step),
    .batch_start   (ctrl_batch_start),
    .frame_done    (ctrl_frame_done),
    .global_kn     (ctrl_global_kn),
    .batch_count   (ctrl_batch_count),
    .busy          (ctrl_busy)
);

// 8组输入缓冲，按lane编号共享读数据
generate
genvar g;
for (g = 0; g < DATA_GROUP; g = g + 1) begin : INPUT_BUFFER_GROUP_INST
    wire group_wr_en;

    assign group_wr_en = ifmap_wr_en && (ifmap_group_sel == g[2:0]);

    input_buffer_group u_input_buffer (
        .clk         (clk),
        .rst_n       (rst_n),
        .wr_en       (group_wr_en),
        .wr_addr     (ifmap_addr), // 工作集内地址（0~139）
        .wr_data     (ifmap_data),
        .rd_en       (ifmap_rd_en),
        .rd_addr     (ifmap_rd_addr[g]),
        .rd_data     (ifmap_rd_data[g]),
        .buffer_sel  (ifmap_buffer_sel)
    );
end
endgenerate

// 8 组输入读数据打包到 PE 输入总线
generate
genvar pack_idx;
for (pack_idx = 0; pack_idx < DATA_GROUP; pack_idx = pack_idx + 1) begin : PE_INPUT_PACK
    assign ifmap_rd_data_bus[pack_idx*8+7:pack_idx*8] = ifmap_rd_data[pack_idx];
    
end
endgenerate

// 32 路权重读数据打包到 PE 权重总线
generate
genvar weight_idx;
for (weight_idx =0 ;weight_idx < CHANNELS; weight_idx = weight_idx + 1) begin
    assign weight_rd_data_bus[weight_idx*8+7:weight_idx*8] = weight_rd_data[weight_idx];
end
endgenerate

// 32 路权重 ROM：每路对应 1 个输出通道
generate
genvar w;
for (w = 0; w < CHANNELS; w = w + 1) begin : WEIGHT_ROM_GROUP_INST
    weight_rom_group #(
        .BASE_ADDR(w * WEIGHT_ROM_DEPTH)
    ) u_weight_rom (
        .clk         (clk),
        .rst_n       (rst_n),
        .rd_en       (weight_rd_en),
        .rd_addr     (weight_rd_addr[w]),
        .rd_data     (weight_rd_data[w])
    );
end
endgenerate

// 32 路偏置读取与打包
generate
genvar b;
for (b = 0; b < CHANNELS; b = b + 1) begin : BIAS_PACK
    wire [15:0] bias_value;

    bias_memory u_bias_memory (
        .clk         (clk),
        .rst_n       (rst_n),
        .rd_en       (1'b1),
        .rd_addr     (b[4:0]),
        .rd_data     (bias_value)
    );

    assign bias_rd_data_bus[b*16+15:b*16] = bias_value;
end
endgenerate

// 256 个 PE 并行计算（32 通道 x 8 lane）
pe_array u_pe_array (
    .clk              (clk),
    .rst_n            (rst_n),
    .ifmap_data_bus   (ifmap_rd_data_bus),
    .weight_data_bus  (weight_rd_data_bus),
    .bias_data_bus    (bias_rd_data_bus),
    .batch_start      (ctrl_batch_start),
    .quant_n          (quant_n),
    .quant_m0         (quant_m0),
    .output_data_bus  (pe_output_data_bus),
    .output_valid_bus (pe_output_valid_bus),
    .pe_busy_bus      (pe_busy_bus),
    .pe_done_bus      (pe_done_bus)
);

// 输出缓冲：保存 Conv1 输出特征图
output_buffer u_output_buffer (
    .clk           (clk),
    .rst_n         (rst_n),
    .wr_en         (out_wr_en),
    .wr_addr_bus   (out_wr_addr_bus),
    .wr_data_bus   (out_wr_data_bus),
    .rd_en         (out_rd_en_bus),
    .rd_addr_bus   (out_rd_addr_bus),
    .rd_data_bus   (out_rd_data_bus)
);

// 输出写回控制：将 PE 结果映射到线性地址
output_write_ctrl u_output_write_ctrl (
    .clk           (clk),
    .rst_n         (rst_n),
    .pe_output_data_bus (pe_output_data_bus),
    .pe_output_valid_bus (pe_output_valid_bus),
    .batch_count   (batch_count_for_write),
    .wr_en         (out_wr_en),
    .wr_addr_bus   (out_wr_addr_bus),
    .wr_data_bus   (out_wr_data_bus),
    .busy          (out_write_busy)
);

// =============================================================================
// 信号连接
// =============================================================================
assign ifmap_rd_en = ctrl_mac_step;
assign weight_rd_en = ctrl_mac_step;
// 只在第 8 组最后一个地址写完时，认为整帧工作集写入完成
assign ifmap_frame_wr_done = ifmap_wr_en && (ifmap_group_sel == 3'd7) && (ifmap_addr == INPUT_BUFFER_DEPTH-1);
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        ifmap_buffer_sel <= 1'b0;
        ifmap_frame_wr_done_d <= 1'b0;
        batch_count_for_write <= 7'b0;
    end else begin
        ifmap_frame_wr_done_d <= ifmap_frame_wr_done;
        if (ifmap_frame_wr_done && !ifmap_frame_wr_done_d) begin
            ifmap_buffer_sel <= ~ifmap_buffer_sel;
        end
        if (ctrl_batch_start) begin
            batch_count_for_write <= ctrl_batch_count;
        end
    end
end

// 当前批次对应的空间点位基址（仅用于地址计算）
assign batch_base_point = ctrl_batch_count;
assign batch_base_row = batch_base_point / OUTPUT_WIDTH;
assign batch_base_col = batch_base_point % OUTPUT_WIDTH;
assign kernel_row = ctrl_global_kn / KERNEL_WIDTH;
assign kernel_col = ctrl_global_kn % KERNEL_WIDTH;

// 输出缓冲读地址：每个通道独立bank，通道内深度80
generate
genvar addr_g;
for (addr_g = 0; addr_g < CHANNELS; addr_g = addr_g + 1) begin : READ_ADDR_GEN
    // 每个通道在同一拍读取同一个 kn 对应的权重
    assign weight_rd_addr[addr_g] = ctrl_global_kn;

    assign out_rd_en_bus[addr_g] = out_rd_en;
    assign out_rd_addr_bus[addr_g*13 +: 13] = (addr_g * 13'd80) + out_rd_addr;
end
endgenerate

generate
genvar ifmap_addr_g;
for (ifmap_addr_g = 0; ifmap_addr_g < DATA_GROUP; ifmap_addr_g = ifmap_addr_g + 1) begin : IFMAP_ADDR_GEN
    // 8个数据缓冲按lane共享，地址范围0~139
    assign ifmap_rd_addr[ifmap_addr_g] = (ctrl_batch_count + kernel_row) * 9'd7 + kernel_col;
end
endgenerate

assign out_rd_data = out_rd_data_bus;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        frame_done_hold <= 1'b0;
    end else if (ctrl_frame_done) begin
        frame_done_hold <= 1'b1;
    end else if (frame_done_hold && !out_write_busy) begin
        frame_done_hold <= 1'b0;
    end
end

assign busy = ctrl_busy || frame_done_hold || out_write_busy;
assign frame_done = frame_done_hold && !out_write_busy;

endmodule

`include "ctrl_unit.v"
`include "input_buffer_group.v"
`include "weight_rom_group.v"
`include "bias_memory.v"
`include "pe_array.v"
`include "output_buffer.v"
`include "output_write_ctrl.v"
`include "pe_core.v"

