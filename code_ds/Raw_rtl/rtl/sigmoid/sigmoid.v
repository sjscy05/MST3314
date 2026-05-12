// =============================================================================
// Sigmoid 查表模块
// 输入：FC 打包输出的两个 INT8（in_data[7:0]、in_data[15:8]）
// 输出：两个 Q1.15 定点概率值（out_data[15:0]、out_data[31:16]）
// 实现：离线生成 256 项 LUT，运行时 1 拍取样 + 1 拍查表
// =============================================================================

module sigmoid (
    // 全局信号
    input  wire        clk,
    input  wire        rst_n,
    
    // 输入接口
    input  wire [15:0] in_data,     // 两个 INT8 输入打包
    input  wire        in_valid,    // 输入有效
    
    // 输出接口
    output reg  [31:0] out_data,    // 两个 Q1.15 输出打包
    output reg         out_valid    // 输出有效
);

// =============================================================================
// 参数定义
// =============================================================================
localparam LUT_SIZE = 256;
localparam LUT_ADDR_WIDTH = 8;

// =============================================================================
// LUT 存储
// =============================================================================
reg [15:0] sigmoid_lut [0:LUT_SIZE-1];

// 用 real 在仿真初始化阶段生成查表数据
integer i;
integer signed_input;
real x, sigmoid_val;
real scale = 0.09915946424007416; // 与训练/量化流程一致的 Linear_Out_Scale
initial begin
    for (i = 0; i < LUT_SIZE; i = i + 1) begin
        // LUT 索引 0..255 映射到有符号 INT8 -128..127
        signed_input = i - 128;
        x = signed_input * scale;
        sigmoid_val = 1.0 / (1.0 + $exp(-x));
        
        // 转成 Q1.15 定点
        sigmoid_lut[i] = $rtoi(sigmoid_val * 32768.0); // 2^15 = 32768
    end
end

// =============================================================================
// 内部信号
// =============================================================================
reg [7:0]  input1_reg, input2_reg;
reg        valid_reg;
reg        lut_valid_reg;
reg [15:0] lut_out1, lut_out2;
wire [7:0] lut_idx1;
wire [7:0] lut_idx2;

// 有符号 INT8 映射到 LUT 索引：idx = value ^ 8'h80
assign lut_idx1 = input1_reg ^ 8'h80;
assign lut_idx2 = input2_reg ^ 8'h80;

// =============================================================================
// 输入寄存（一级流水）
// =============================================================================
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        input1_reg <= 8'b0;
        input2_reg <= 8'b0;
        valid_reg <= 1'b0;
    end else begin
        if (in_valid) begin
            input1_reg <= in_data[7:0];
            input2_reg <= in_data[15:8];
            valid_reg <= 1'b1;
        end else begin
            valid_reg <= 1'b0;
        end
    end
end

// =============================================================================
// LUT 查表（二级流水）
// =============================================================================
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        lut_out1 <= 16'b0;
        lut_out2 <= 16'b0;
        lut_valid_reg <= 1'b0;
    end else begin
        if (valid_reg) begin
            // 同拍读取两个通道概率
            lut_out1 <= sigmoid_lut[lut_idx1];
            lut_out2 <= sigmoid_lut[lut_idx2];
            lut_valid_reg <= 1'b1;
        end else begin
            lut_valid_reg <= 1'b0;
        end
    end
end

// =============================================================================
// 输出打包
// =============================================================================
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        out_data <= 32'b0;
        out_valid <= 1'b0;
    end else begin
        out_valid <= lut_valid_reg;
        if (lut_valid_reg) begin
            out_data <= {lut_out2, lut_out1}; // 高16位对应 in_data[15:8]
        end
    end
end

// 仿真统计（仅用于调试）
// synthesis translate_off
integer sigmoid_computations;
initial sigmoid_computations = 0;

always @(posedge clk) begin
    if (out_valid) begin
        sigmoid_computations <= sigmoid_computations + 1;
    end
end

// synthesis translate_on


endmodule
