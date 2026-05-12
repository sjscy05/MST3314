// =============================================================================
// FC顶层
// 数据流：Flatten(288点INT8) -> 两个神经元(各288次MAC) -> 打包16位输出
// 量化：out = saturate((acc + bias) * m0 >> n)
// 输出协议：两次PE输出(2个类别)打包为 out_data[15:0]，out_valid拉高1拍
// =============================================================================

module fc_layer (
    // 全局信号
    input  wire        clk,
    input  wire        rst_n,
    
    // 控制信号
    input  wire        start,            // 开始计算当前帧
    
    // 来自Flatten/FC输入缓冲写口
    input  wire [7:0]  ifmap_data,
    input  wire        ifmap_wr_en,      // 输入缓冲 写使能
    input  wire [8:0]  ifmap_addr,
    
    // 量化参数
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,
    
    // 输出接口
    output reg  [15:0] out_data,
    output reg         out_valid,
    
    // 状态信号
    output wire        busy,
    output wire        frame_done
);

// =============================================================================
// 参数定义
// =============================================================================
localparam INPUT_DIM         = 288;
localparam OUTPUT_DIM        = 2;

// =============================================================================
// 内部信号定义
// =============================================================================
wire        ctrl_mac_step;
wire        ctrl_batch_start;
wire        ctrl_batch_done;
wire        ctrl_frame_done;
wire [8:0]  ctrl_global_kn;
wire        ctrl_output_idx;
wire        ctrl_busy;

wire [7:0]  fc_input_rd_data;
wire [8:0]  fc_input_rd_addr;
wire        fc_input_rd_en;

wire [7:0]  fc_weight_rd_data;
wire [9:0]  fc_weight_rd_addr;
wire        fc_weight_rd_en;

wire [15:0] fc_bias_rd_data;
wire        fc_bias_rd_addr;

wire [7:0]  pe_output_data;
wire        pe_output_valid;

// =============================================================================
// 子模块例化
// =============================================================================
ctrl_unit_fc u_ctrl_unit (
    .clk         (clk),
    .rst_n       (rst_n),
    .start       (start),
    .mac_step    (ctrl_mac_step),
    .batch_start (ctrl_batch_start),
    .batch_done  (ctrl_batch_done),
    .frame_done  (ctrl_frame_done),
    .global_kn   (ctrl_global_kn),
    .output_idx  (ctrl_output_idx),
    .busy        (ctrl_busy)
);

input_buffer_fc u_input_buffer (
    .clk        (clk),
    .rst_n      (rst_n),
    .wr_en      (ifmap_wr_en),
    .wr_addr    (ifmap_addr),
    .wr_data    (ifmap_data),
    .rd_en      (fc_input_rd_en),
    .rd_addr    (fc_input_rd_addr),
    .rd_data    (fc_input_rd_data)
);

weight_rom_fc u_weight_rom (
    .clk       (clk),
    .rst_n     (rst_n),
    .rd_en     (fc_weight_rd_en),
    .rd_addr   (fc_weight_rd_addr),
    .rd_data   (fc_weight_rd_data)
);

bias_memory_fc u_bias_memory (
    .clk      (clk),
    .rst_n    (rst_n),
    .rd_en    (1'b1),
    .rd_addr  (fc_bias_rd_addr),
    .rd_data  (fc_bias_rd_data)
);

fc_pe_core u_fc_pe_core (
    .clk          (clk),
    .rst_n        (rst_n),
    .ifmap_data   (fc_input_rd_data),
    .weight_data  (fc_weight_rd_data),
    .bias_data    (fc_bias_rd_data),
    .mac_step     (ctrl_mac_step),
    .start        (ctrl_batch_start),
    .quant_n      (quant_n),
    .quant_m0     (quant_m0),
    .output_data  (pe_output_data),
    .output_valid (pe_output_valid),
    .output_ready (1'b1),
    .pe_busy      (),
    .pe_done      ()
);

assign fc_input_rd_en = ctrl_mac_step;
assign fc_weight_rd_en = ctrl_mac_step;
reg fc_output_sel;
// 在每个 batch 起始拍锁存输出通道，确保一个 batch 内 bias/weight 选择稳定
// 注意：权重地址需要 10bit 覆盖 0..575，避免第二神经元地址回卷
assign fc_bias_rd_addr = fc_output_sel;
assign fc_input_rd_addr = ctrl_global_kn;
assign fc_weight_rd_addr = {1'b0, ctrl_global_kn} + (fc_output_sel ? 10'd288 : 10'd0);

assign busy = ctrl_busy;
assign frame_done = ctrl_frame_done;

reg fc_word_half_sel;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        fc_output_sel <= 1'b0;
    end else if (ctrl_batch_start && !ctrl_mac_step) begin
        fc_output_sel <= ctrl_output_idx;
    end
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        out_data <= 16'b0;
        out_valid <= 1'b0;
        fc_word_half_sel <= 1'b0;
    end else begin
        out_valid <= 1'b0;
        if (start) begin
            fc_word_half_sel <= 1'b0;
        end
        if (pe_output_valid) begin
            // 两个8-bit类别结果按低字节/高字节顺序打包
            if (fc_word_half_sel == 1'b0) begin
                out_data[7:0] <= pe_output_data;
                fc_word_half_sel <= 1'b1;
            end else begin
                out_data[15:8] <= pe_output_data;
                out_valid <= 1'b1;
                fc_word_half_sel <= 1'b0;
            end
        end
    end
end

endmodule

`include "ctrl_unit_fc.v"
`include "input_buffer_fc.v"
`include "weight_rom_fc.v"
`include "bias_memory_fc.v"
`include "fc_pe_core.v"
