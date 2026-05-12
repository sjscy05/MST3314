// =============================================================================
// CNN Top
// 单时钟顶层：串接 Conv1 -> Depthwise -> Pointwise -> Pool/Flatten -> FC -> Sigmoid
// 主要职责：
// 1) 连接各子模块数据通路与 done/start 控制
// 2) 管理输入分发和输出 FIFO 接口
// 3) 提供统一量化参数与同步复位
// =============================================================================

module cnn_top (
    // 全局信号
    input  wire        clk,          // 全局时钟
    input  wire        rst_n,        // 异步低有效复位
    input  wire        start,        // 启动一帧处理
    
    // 输入接口
    input  wire [7:0]  input_data,   // 输入像素流
    input  wire        input_valid,  // 输入数据有效
    output wire        input_ready,  // 输入分发器就绪
    
    // 输出接口
    output wire [31:0] output_data,  // Sigmoid 输出打包数据
    output wire        output_valid, // 输出数据有效
    input  wire        output_ready, // 下游消费就绪
    
    // 输出 FIFO 状态
    output wire        fifo_full,
    output wire        fifo_empty,
    output wire        fifo_almost_full,
    output wire        fifo_almost_empty,
    
    // 中断输出
    output wire        irq_out,      // FIFO 状态变化中断
    
    // 配置状态
    input  wire        config_done   // 参数加载完成
);

// =============================================================================
// 内部信号定义
// =============================================================================

// 复位直连
wire rst_n_sync;

// input_distributor -> conv1 写口
wire [7:0]  ifmap_data_conv1;
wire        ifmap_wr_en_conv1;
wire [2:0]  ifmap_group_sel_conv1;
wire [8:0]  ifmap_addr_conv1;
wire        input_distributor_busy;
wire        input_distributor_frame_done;
wire        input_distributor_data_valid;
wire [2:0]  input_distributor_error_code;

// global_ctrl 状态输出
wire        global_data_ready;
wire [2:0]  global_error_state;

// Conv1 控制与读口
wire        conv1_start;
wire        conv1_busy;
wire        conv1_frame_done;
wire        conv1_out_rd_en;
wire [12:0] conv1_out_rd_addr;
wire [7:0]  conv1_out_rd_data;

// Depthwise 控制与读口
wire        depthwise_start;
wire        depthwise_busy;
wire        depthwise_frame_done;
wire        depthwise_ifmap_rd_en;
wire [12:0] depthwise_ifmap_addr;
wire [255:0] depthwise_ifmap_data;
wire        depthwise_out_rd_en;
wire [10:0] depthwise_out_rd_addr;
wire [7:0]  depthwise_out_rd_data;

// Pointwise 控制与读口
wire        pointwise_start;
wire        pointwise_busy;
wire        pointwise_frame_done;
wire        pointwise_ifmap_rd_en;
wire [10:0] pointwise_ifmap_addr;
wire [7:0]  pointwise_ifmap_data;
wire        pointwise_out_rd_en;
wire [10:0] pointwise_out_rd_addr;
wire [7:0]  pointwise_out_rd_data;

// Pointwise 输出流入池化/展平
wire [7:0]  pool_flatten_data;
wire        pool_flatten_en;
wire [10:0] pool_flatten_addr;
wire        pool_flatten_done;
wire [7:0]  pool_out_data;
wire        pool_out_wr_en;
wire [8:0]  pool_out_addr;
wire        pool_done;
wire [10:0] flatten_in_addr;

// FC 接口
wire        fc_start;
wire        fc_busy;
wire        fc_frame_done;
wire [7:0]  fc_in_data;
wire        fc_in_wr_en;
wire [8:0]  fc_in_addr;
wire [15:0] fc_out_data;  // 2 类 int8 打包
wire        fc_out_valid;

// Sigmoid 输出
wire [31:0] sigmoid_out_data;
wire        sigmoid_out_valid;

// 各级缓冲切换脉冲
wire        buf_switch_conv1;
wire        buf_switch_depthwise;
wire        buf_switch_pointwise;
wire        buf_switch_fc;

// 固定量化参数
wire [4:0]  quant_n_conv1 = 5'd14;
wire [15:0] quant_m0_conv1 = 16'd111;
wire [4:0]  quant_n_depthwise = 5'd11;
wire [15:0] quant_m0_depthwise = 16'd59;
wire [4:0]  quant_n_pointwise = 5'd13;
wire [15:0] quant_m0_pointwise = 16'd69;
wire [4:0]  quant_n_fc = 5'd15;
wire [15:0] quant_m0_fc = 16'd11;

// =============================================================================
// 顶层连接
// =============================================================================

// 顶层各模块统一使用外部复位
assign rst_n_sync = rst_n;

// 全局控制器
global_ctrl u_global_ctrl (
    .clk                   (clk),
    .rst_n                 (rst_n_sync),
    .start                 (start),
    .config_done           (config_done),
    .conv1_frame_done      (conv1_frame_done),
    .depthwise_frame_done  (depthwise_frame_done),
    .pointwise_frame_done  (pointwise_frame_done),
    .fc_frame_done         (fc_frame_done),
    .conv1_start           (conv1_start),
    .depthwise_start       (depthwise_start),
    .pointwise_start       (pointwise_start),
    .fc_start              (fc_start),
    .buf_switch_conv1      (buf_switch_conv1),
    .buf_switch_depthwise  (buf_switch_depthwise),
    .buf_switch_pointwise  (buf_switch_pointwise),
    .buf_switch_fc         (buf_switch_fc),
    .input_distributor_frame_done (input_distributor_frame_done),
    .data_ready            (global_data_ready),
    .error_state           (global_error_state)
);

// 输入分发：300 点 -> 8 组 20x7
input_distributor u_input_distributor (
    .clk           (clk),
    .rst_n         (rst_n_sync),
    .start         (start),
    .input_data    (input_data),
    .input_valid   (input_valid),
    .input_ready   (input_ready),
    .ifmap_data    (ifmap_data_conv1),
    .ifmap_wr_en   (ifmap_wr_en_conv1),
    .ifmap_group_sel(ifmap_group_sel_conv1),
    .ifmap_addr    (ifmap_addr_conv1),
    .busy          (input_distributor_busy),
    .frame_done    (input_distributor_frame_done),
    .data_valid    (input_distributor_data_valid),
    .error_code    (input_distributor_error_code)
);

// Conv1
conv1_layer u_conv1_layer (
    .clk              (clk),
    .rst_n            (rst_n_sync),
    .start            (conv1_start),
    .ifmap_data       (ifmap_data_conv1),
    .ifmap_wr_en      (ifmap_wr_en_conv1),
    .ifmap_group_sel  (ifmap_group_sel_conv1),
    .ifmap_addr       (ifmap_addr_conv1),
    .quant_n          (quant_n_conv1),
    .quant_m0         (quant_m0_conv1),
    .out_rd_en        (depthwise_ifmap_rd_en),
    .out_rd_addr      (depthwise_ifmap_addr),
    .out_rd_data      (depthwise_ifmap_data),
    .busy             (conv1_busy),
    .frame_done       (conv1_frame_done)
);

// Depthwise
depthwise_layer u_depthwise_layer (
    .clk              (clk),
    .rst_n            (rst_n_sync),
    .start            (depthwise_start),
    .ifmap_data       (depthwise_ifmap_data),
    .ifmap_rd_en      (depthwise_ifmap_rd_en),
    .ifmap_addr       (depthwise_ifmap_addr),
    .quant_n          (quant_n_depthwise),
    .quant_m0         (quant_m0_depthwise),
    .out_rd_en        (pointwise_ifmap_rd_en),
    .out_rd_addr      (pointwise_ifmap_addr),
    .out_rd_data      (pointwise_ifmap_data),
    .busy             (depthwise_busy),
    .frame_done       (depthwise_frame_done)
);

// Pointwise
pointwise_layer u_pointwise_layer (
    .clk              (clk),
    .rst_n            (rst_n_sync),
    .start            (pointwise_start),
    .ifmap_data       (pointwise_ifmap_data),
    .ifmap_rd_en      (pointwise_ifmap_rd_en),
    .ifmap_addr       (pointwise_ifmap_addr),
    .quant_n          (quant_n_pointwise),
    .quant_m0         (quant_m0_pointwise),
    .out_rd_en        (1'b0),
    .out_rd_addr      (11'b0),
    .out_rd_data      (),
    .out_stream_data  (pool_flatten_data),
    .out_stream_valid (pool_flatten_en),
    .out_stream_addr  (pool_flatten_addr),
    .busy             (pointwise_busy),
    .frame_done       (pointwise_frame_done)
);

pooling u_pooling (
    .clk      (clk),
    .rst_n    (rst_n_sync),
    .in_data  (pool_flatten_data),
    .in_valid (pool_flatten_en),
    .in_stream_addr(pool_flatten_addr),
    .in_addr  (),
    .out_data (pool_out_data),
    .out_wr_en(pool_out_wr_en),
    .out_addr (pool_out_addr),
    .done     (pool_done)
);

// Flatten 后输出 288 点作为 FC 输入
flatten u_flatten (
    .clk         (clk),
    .rst_n       (rst_n_sync),
    .in_data     (pool_out_data),
    .in_valid    (pool_out_wr_en),
    .in_addr     (flatten_in_addr),
    .out_data    (fc_in_data),
    .out_wr_en   (fc_in_wr_en),
    .out_addr    (fc_in_addr),
    .done        (pool_flatten_done)
);

// FC 分类层
fc_layer u_fc_layer (
    .clk              (clk),
    .rst_n            (rst_n_sync),
    .start            (pool_flatten_done), // Flatten 完成即启动 FC
    .ifmap_data       (fc_in_data),
    .ifmap_wr_en      (fc_in_wr_en),
    .ifmap_addr       (fc_in_addr),
    .quant_n          (quant_n_fc),
    .quant_m0         (quant_m0_fc),
    .out_data         (fc_out_data),      // 两类输出打包
    .out_valid        (fc_out_valid),     // 输出数据有效
    .busy             (fc_busy),
    .frame_done       (fc_frame_done)
);

// Sigmoid 后处理
sigmoid u_sigmoid (
    .clk        (clk),
    .rst_n      (rst_n_sync),
    .in_data    (fc_out_data),
    .in_valid   (fc_out_valid),
    .out_data   (sigmoid_out_data),
    .out_valid  (sigmoid_out_valid)
);

// 输出接口与 FIFO
output_interface u_output_interface (
    .clk               (clk),
    .rst_n             (rst_n_sync),
    .sigmoid_data      (sigmoid_out_data),
    .sigmoid_valid     (sigmoid_out_valid),
    .out_data          (output_data),
    .out_valid         (output_valid),
    .out_ready         (output_ready),
    .fifo_full         (fifo_full),
    .fifo_empty        (fifo_empty),
    .fifo_almost_full  (fifo_almost_full),
    .fifo_almost_empty (fifo_almost_empty),
    .irq_out           (irq_out)
);

// =============================================================================
// 调试统计
// =============================================================================

// synthesis translate_off
reg [31:0] frame_counter;
initial frame_counter = 32'b0;

always @(posedge clk or negedge rst_n_sync) begin
    if (!rst_n_sync) begin
        frame_counter <= 32'b0;
    end else if (sigmoid_out_valid) begin
        frame_counter <= frame_counter + 1;
    end
end

// 调试计数：统计产生的输出帧数
integer mac_operations_total;
initial mac_operations_total = 0;

always @(posedge clk) begin
    // 预留性能统计钩子
end
// synthesis translate_on

endmodule
