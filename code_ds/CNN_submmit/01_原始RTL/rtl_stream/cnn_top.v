// =============================================================================
// CNN Top
// 单时钟顶层：串接 Conv1 -> Depthwise -> Pointwise -> Pool/Flatten -> FC -> Sigmoid
// 优化：32B/cycle输入、32-bank PW输出、宽pooling/flatten接口
// =============================================================================

module cnn_top (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,

    // Wide input interface (32 bytes per cycle)
    input  wire [255:0] input_data_wide,
    input  wire        input_valid,
    output wire        input_ready,

    // Output interface
    output wire [31:0] output_data,
    output wire        output_valid,
    input  wire        output_ready,

    // Output FIFO status
    output wire        fifo_full,
    output wire        fifo_empty,
    output wire        fifo_almost_full,
    output wire        fifo_almost_empty,

    output wire        irq_out,
    input  wire        config_done
);

// =============================================================================
// Internal signals
// =============================================================================

wire rst_n_sync;

// input_distributor -> conv1 wide write
wire [255:0] ifmap_data_bus_conv1;
wire [7:0]   ifmap_wr_en_bus_conv1;
wire [8:0]   ifmap_base_addr_conv1;
wire        input_distributor_busy;
wire        input_distributor_frame_done;
wire        input_distributor_data_valid;
wire [2:0]  input_distributor_error_code;

// global_ctrl
wire        global_data_ready;
wire [2:0]  global_error_state;

// Conv1
wire        conv1_start;
wire        conv1_busy;
wire        conv1_frame_done;

// Depthwise
wire        depthwise_start;
wire        depthwise_busy;
wire        depthwise_frame_done;
wire        depthwise_ifmap_rd_en;
wire [12:0] depthwise_ifmap_addr;
wire [255:0] depthwise_ifmap_data;

// Pointwise
wire        pointwise_start;
wire        pointwise_busy;
wire        pointwise_frame_done;

// DW wide read -> PW
wire        pw_dw_wide_rd_en;
wire [5:0]  pw_dw_wide_rd_point;
wire [255:0] pw_dw_wide_rd_data;

// PW wide stream -> Pooling
wire [255:0] pool_flatten_data_wide;
wire        pool_flatten_en;
wire [5:0]  pool_flatten_point;

// Pooling wide -> Flatten
wire [255:0] pool_out_data_wide;
wire        pool_out_wr_en;
wire [3:0]  pool_out_pool_idx;
wire        pool_done;

// Flatten wide -> FC
wire [255:0] fc_in_data_wide;
wire        fc_in_wr_en;
wire [3:0]  fc_in_pool_idx;
wire        pool_flatten_done;

// FC
wire        fc_start;
wire        fc_busy;
wire        fc_frame_done;
wire [15:0] fc_out_data;
wire        fc_out_valid;

// Sigmoid
wire [31:0] sigmoid_out_data;
wire        sigmoid_out_valid;

// Buffer switches
wire        buf_switch_conv1;
wire        buf_switch_depthwise;
wire        buf_switch_pointwise;
wire        buf_switch_fc;

// Pipeline progress
wire [3:0]  conv1_progress;
wire [5:0]  dw_progress;

// Quantization parameters
wire [4:0]  quant_n_conv1 = 5'd14;
wire [15:0] quant_m0_conv1 = 16'd111;
wire [4:0]  quant_n_depthwise = 5'd11;
wire [15:0] quant_m0_depthwise = 16'd59;
wire [4:0]  quant_n_pointwise = 5'd13;
wire [15:0] quant_m0_pointwise = 16'd69;
wire [4:0]  quant_n_fc = 5'd15;
wire [15:0] quant_m0_fc = 16'd11;

// 子模块仍驱动的输出在顶层未使用；空端口 () 会产生 IDS_UNCONNECTED 及异常 max_fanout DRC
wire [7:0]  unused_dw_out_rd_data;

// =============================================================================
// Module instances
// =============================================================================

assign rst_n_sync = rst_n;

global_ctrl u_global_ctrl (
    .clk                   (clk),
    .rst_n                 (rst_n_sync),
    .start                 (start),
    .config_done           (config_done),
    .conv1_frame_done      (conv1_frame_done),
    .depthwise_frame_done  (depthwise_frame_done),
    .pointwise_frame_done  (pointwise_frame_done),
    .fc_frame_done         (fc_frame_done),
    .conv1_progress        (conv1_progress),
    .dw_progress           (dw_progress),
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

input_distributor u_input_distributor (
    .clk             (clk),
    .rst_n           (rst_n_sync),
    .start           (start),
    .input_data_wide (input_data_wide),
    .input_valid     (input_valid),
    .input_ready     (input_ready),
    .ifmap_data_bus  (ifmap_data_bus_conv1),
    .ifmap_wr_en_bus (ifmap_wr_en_bus_conv1),
    .ifmap_base_addr (ifmap_base_addr_conv1),
    .busy            (input_distributor_busy),
    .frame_done      (input_distributor_frame_done),
    .data_valid      (input_distributor_data_valid),
    .error_code      (input_distributor_error_code)
);

conv1_layer u_conv1_layer (
    .clk              (clk),
    .rst_n            (rst_n_sync),
    .start            (conv1_start),
    .ifmap_data_bus   (ifmap_data_bus_conv1),
    .ifmap_wr_en_bus  (ifmap_wr_en_bus_conv1),
    .ifmap_base_addr  (ifmap_base_addr_conv1),
    .quant_n          (quant_n_conv1),
    .quant_m0         (quant_m0_conv1),
    .out_rd_en        (depthwise_ifmap_rd_en),
    .out_rd_addr      (depthwise_ifmap_addr),
    .out_rd_data      (depthwise_ifmap_data),
    .busy             (conv1_busy),
    .frame_done       (conv1_frame_done),
    .conv1_progress   (conv1_progress)
);

depthwise_layer u_depthwise_layer (
    .clk              (clk),
    .rst_n            (rst_n_sync),
    .start            (depthwise_start),
    .ifmap_data       (depthwise_ifmap_data),
    .ifmap_rd_en      (depthwise_ifmap_rd_en),
    .ifmap_addr       (depthwise_ifmap_addr),
    .quant_n          (quant_n_depthwise),
    .quant_m0         (quant_m0_depthwise),
    .out_rd_en        (1'b0),
    .out_rd_addr      (11'b0),
    .out_rd_data      (unused_dw_out_rd_data),
    .wide_rd_en       (pw_dw_wide_rd_en),
    .wide_rd_point    (pw_dw_wide_rd_point),
    .wide_rd_data     (pw_dw_wide_rd_data),
    .busy             (depthwise_busy),
    .frame_done       (depthwise_frame_done),
    .conv1_progress   (conv1_progress),
    .dw_progress      (dw_progress)
);

pointwise_layer u_pointwise_layer (
    .clk              (clk),
    .rst_n            (rst_n_sync),
    .start            (pointwise_start),
    .dw_wide_rd_en    (pw_dw_wide_rd_en),
    .dw_wide_rd_point (pw_dw_wide_rd_point),
    .dw_wide_rd_data  (pw_dw_wide_rd_data),
    .quant_n          (quant_n_pointwise),
    .quant_m0         (quant_m0_pointwise),
    .out_stream_data_wide (pool_flatten_data_wide),
    .out_stream_valid     (pool_flatten_en),
    .out_stream_point     (pool_flatten_point),
    .dw_progress      (dw_progress),
    .busy             (pointwise_busy),
    .frame_done       (pointwise_frame_done)
);

pooling u_pooling (
    .clk           (clk),
    .rst_n         (rst_n_sync),
    .in_data_wide  (pool_flatten_data_wide),
    .in_valid      (pool_flatten_en),
    .in_point_idx  (pool_flatten_point),
    .out_data_wide (pool_out_data_wide),
    .out_wr_en     (pool_out_wr_en),
    .out_pool_idx  (pool_out_pool_idx),
    .done          (pool_done)
);

flatten u_flatten (
    .clk          (clk),
    .rst_n        (rst_n_sync),
    .in_data_wide (pool_out_data_wide),
    .in_valid     (pool_out_wr_en),
    .in_pool_idx  (pool_out_pool_idx),
    .out_data_wide(fc_in_data_wide),
    .out_wr_en    (fc_in_wr_en),
    .out_pool_idx (fc_in_pool_idx),
    .done         (pool_flatten_done)
);

fc_layer u_fc_layer (
    .clk              (clk),
    .rst_n            (rst_n_sync),
    .start            (pool_flatten_done),
    .ifmap_data_wide  (fc_in_data_wide),
    .ifmap_wr_en      (fc_in_wr_en),
    .ifmap_pool_idx   (fc_in_pool_idx),
    .quant_n          (quant_n_fc),
    .quant_m0         (quant_m0_fc),
    .out_data         (fc_out_data),
    .out_valid        (fc_out_valid),
    .busy             (fc_busy),
    .frame_done       (fc_frame_done)
);

sigmoid u_sigmoid (
    .clk        (clk),
    .rst_n      (rst_n_sync),
    .in_data    (fc_out_data),
    .in_valid   (fc_out_valid),
    .out_data   (sigmoid_out_data),
    .out_valid  (sigmoid_out_valid)
);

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

endmodule
