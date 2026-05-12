// PE核心模块实现卷积计算：乘加、加偏置、定点量化与输出握手。状态机分为 IDLE、MAC_ACCUM、POST_PROC、OUTPUT。
//- 在IDLE状态，等待开始信号，当接收到start信号时，进入MAC_ACCUM状态。
//- 在MAC_ACCUM状态，进行77次乘加操作，将输入特征图数据与权重数据相乘并累加到一个32位的累加器中。每完成一次乘加操作，mac_counter递增，直到达到预定的MAC_COUNT。
//- 在POST_PROC状态，将累加结果与偏置相加后先经过ReLU，再进行量化（乘M0并算术右移n位），最后饱和到INT8范围。
//- 在OUTPUT状态，输出数据有效信号，并等待外部准备好接收数据后返回IDLE状态。
//模块还提供了pe_busy和pe_done信号，分别指示PE正在工作和工作

module pe_core (
    // 全局信号
    input  wire        clk,
    input  wire        rst_n,
    
    // PE输入数据
    input  wire [7:0]  ifmap_data,     // 输入特征图数据
    input  wire [7:0]  weight_data,    // 当前 kn 对应的权重
    input  wire [15:0] bias_data,      // 当前输出通道偏置
    
    // 控制信号
    input  wire        start,          // 开始信号

    // 量化参数
    input  wire [4:0]  quant_n,        
    input  wire [15:0] quant_m0,     
    
    // 输出接口
    output reg  [7:0]  output_data,    // 输出数据
    output reg         output_valid,   // 输出数据有效
    input  wire        output_ready,   // 输出准备好接收数据
    
    // 状态信号
    output wire        pe_busy,        // 正在工作
    output wire        pe_done         // 工作完成
);

// =============================================================================
// 参数定义
// =============================================================================
localparam MAC_COUNT = 77;  // 卷积核大小

// =============================================================================
// 状态定义
// =============================================================================
localparam IDLE        = 2'b00;
localparam MAC_ACCUM   = 2'b01;
localparam POST_PROC   = 2'b10;
localparam OUTPUT      = 2'b11;

reg [1:0] state, next_state;

// =============================================================================
// 内部寄存器
// =============================================================================
reg [31:0] accumulator;     // 卷积累加器
reg [6:0]  mac_counter;     // MAC操作计数器

// 后处理寄存器
reg signed [31:0] bias_extended;   // 累加值加偏置后的结果
reg signed [31:0] relu_result;     // ReLU激活后的结果
reg signed [47:0] quant_product;   // 量化乘法结果（INT32 x INT16）
reg signed [31:0] quant_shifted;   // 量化后有符号结果

// 单拍乘法结果（输入与权重）
wire [15:0] mul_result;
assign mul_result = $signed(ifmap_data) * $signed(weight_data);

// =============================================================================
// 状态机说明
// =============================================================================

// 状态跳转
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= IDLE;
    end else begin
        state <= next_state;
    end
end

// 下一状态逻辑
always @(*) begin
    next_state = state;
    case (state)
        IDLE: begin
            if (start) begin
                next_state = MAC_ACCUM;
            end
        end
        
        MAC_ACCUM: begin
            if (mac_counter == MAC_COUNT - 1) begin
                next_state = POST_PROC;
            end
        end
        
        POST_PROC: begin
            next_state = OUTPUT;
        end
        
        OUTPUT: begin
            if (output_ready) begin
                next_state = IDLE;
            end
        end
        
        default: begin
            next_state = IDLE;
        end
    endcase
end

// 状态行为
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        mac_counter <= 7'b0;
        accumulator <= 32'b0;
        output_valid <= 1'b0;
        output_data <= 8'b0;
    end else begin
        // 默认值
        output_valid <= 1'b0;
        
        case (state)
            IDLE: begin
                mac_counter <= 7'b0;
                accumulator <= 32'b0;
            end
            
            MAC_ACCUM: begin
                // MAC操作：累加乘积结果
                accumulator <= accumulator + $signed({{16{mul_result[15]}}, mul_result});
                mac_counter <= mac_counter + 1;
            end
            
            POST_PROC: begin
                // 参数与量化
                bias_extended = $signed(accumulator) + $signed({{16{bias_data[15]}}, bias_data});

                // ReLU：负值截断为0
                if (bias_extended < 0)
                    relu_result = 0;
                else
                    relu_result = bias_extended;

                // 量化：乘M0后按n做算术右移
                quant_product = relu_result * $signed(quant_m0);
                quant_shifted = quant_product >>> quant_n;

                // ReLU后输出限定为非负，饱和到 int8 区间 [0, 127]
                if (quant_shifted > 32'sd127) begin
                    output_data <= 8'sd127;
                end else if (quant_shifted < 0) begin
                    output_data <= 8'sd0;
                end else begin
                    output_data <= quant_shifted[7:0];
                end
            end
            
            OUTPUT: begin
                output_valid <= 1'b1;
            end
        endcase
    end
end

// =============================================================================
// 状态信号
// =============================================================================
assign pe_busy = (state != IDLE);
assign pe_done = (state == OUTPUT);

// =============================================================================
// 调试相关说明
// =============================================================================

// synthesis translate_off
integer pe_mac_operations;
initial pe_mac_operations = 0;

always @(posedge clk) begin
    if (state == MAC_ACCUM) begin
        pe_mac_operations <= pe_mac_operations + 1;
    end
end
// synthesis translate_on

endmodule

