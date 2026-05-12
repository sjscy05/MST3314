// =============================================================================
// 输出接口模块
// 功能：把 sigmoid 输出写入小型 FIFO，并按 out_ready 握手读出
// 额外提供：FIFO 水位状态与中断脉冲
// =============================================================================

module output_interface (
    // 全局信号
    input  wire        clk,
    input  wire        rst_n,
    
    // 来自 sigmoid 的输入
    input  wire [31:0] sigmoid_data,      // 打包后的两个 Q1.15 概率
    input  wire        sigmoid_valid,     // 输入有效
    
    // 下游读出接口
    output reg  [31:0] out_data,          // 输出数据
    output reg         out_valid,         // 输出有效
    input  wire        out_ready,         // 下游就绪
    
    // FIFO 状态与中断
    output wire        fifo_full,         // FIFO 满
    output wire        fifo_empty,        // FIFO 空
    output wire        fifo_almost_full,  // FIFO 接近满
    output wire        fifo_almost_empty, // FIFO 接近空
    output reg         irq_out            // 中断输出（状态边沿触发）
);

// =============================================================================
// 参数定义
// =============================================================================
localparam FIFO_DEPTH      = 8;
localparam FIFO_ADDR_WIDTH = 3;
localparam ALMOST_FULL     = 6;  // 接近满阈值
localparam ALMOST_EMPTY    = 2;  // 接近空阈值

// =============================================================================
// FIFO 存储体
// =============================================================================
reg [31:0] fifo_mem [0:FIFO_DEPTH-1];

// SRAM 宏镜像（8x32 使用 32x32 宏，地址仅用低8词）
wire [31:0] fifo_sram_q;
reg         fifo_sram_cen;
reg         fifo_sram_wen;
reg  [4:0]  fifo_sram_addr;
reg  [31:0] fifo_sram_d;

S018V3EBCDSP_X8Y4D32_PR u_fifo_sram (
    .Q   (fifo_sram_q),
    .CLK (clk),
    .CEN (fifo_sram_cen),
    .WEN (fifo_sram_wen),
    .A   (fifo_sram_addr),
    .D   (fifo_sram_d)
);

// =============================================================================
// FIFO 指针与计数
// =============================================================================
reg [FIFO_ADDR_WIDTH-1:0] write_ptr;
reg [FIFO_ADDR_WIDTH-1:0] read_ptr;
reg [FIFO_ADDR_WIDTH:0]   entry_count; // 当前 FIFO 有效项数

// =============================================================================
// 内部信号
// =============================================================================
wire        fifo_write_en;
wire        fifo_read_en;
reg         overflow_detected;
reg         underflow_detected;
reg [3:0]   overflow_counter;
reg [3:0]   underflow_counter;

// 写入条件：输入有效且 FIFO 未满
assign fifo_write_en = sigmoid_valid && !fifo_full;

// 读取条件：下游就绪且 FIFO 非空
assign fifo_read_en = out_ready && !fifo_empty;

// FIFO 状态信号
assign fifo_full = (entry_count == FIFO_DEPTH);
assign fifo_empty = (entry_count == 0);
assign fifo_almost_full = (entry_count >= ALMOST_FULL);
assign fifo_almost_empty = (entry_count <= ALMOST_EMPTY);

// 写侧逻辑
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        write_ptr <= 0;
        overflow_detected <= 1'b0;
        overflow_counter <= 4'b0;
    end else begin
        if (fifo_write_en) begin
            // 数据写入 FIFO
            fifo_mem[write_ptr] <= sigmoid_data;
            
            // 写指针回卷
            if (write_ptr == FIFO_DEPTH - 1) begin
                write_ptr <= 0;
            end else begin
                write_ptr <= write_ptr + 1;
            end
            
            // 理论保护：检测写满仍写
            if (fifo_full) begin
                overflow_detected <= 1'b1;
                overflow_counter <= overflow_counter + 1;
            end
        end else begin
            overflow_detected <= 1'b0;
        end
    end
end

// 读侧逻辑
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        read_ptr <= 0;
        out_data <= 32'b0;
        out_valid <= 1'b0;
        underflow_detected <= 1'b0;
        underflow_counter <= 4'b0;
    end else begin
        // 默认无输出
        out_valid <= 1'b0;
        underflow_detected <= 1'b0;
        
        if (fifo_read_en) begin
            // 读取 FIFO
            out_data <= fifo_mem[read_ptr];
            out_valid <= 1'b1;
            
            // 读指针回卷
            if (read_ptr == FIFO_DEPTH - 1) begin
                read_ptr <= 0;
            end else begin
                read_ptr <= read_ptr + 1;
            end
            
            // 理论保护：检测读空仍读
            if (fifo_empty) begin
                underflow_detected <= 1'b1;
                underflow_counter <= underflow_counter + 1;
            end
        end
    end
end

// FIFO 项数统计
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        entry_count <= 0;
    end else begin
        case ({fifo_write_en, fifo_read_en})
            2'b00: entry_count <= entry_count;      // 无读写
            2'b01: entry_count <= entry_count - 1;  // 仅读
            2'b10: entry_count <= entry_count + 1;  // 仅写
            2'b11: entry_count <= entry_count;      // 同时读写，项数不变
        endcase
    end
end

// SRAM 镜像访问：优先写，其次读
always @(*) begin
    fifo_sram_cen = 1'b1;
    fifo_sram_wen = 1'b1;
    fifo_sram_addr = 5'b0;
    fifo_sram_d = 32'b0;

    if (fifo_write_en) begin
        fifo_sram_cen = 1'b0;
        fifo_sram_wen = 1'b0;
        fifo_sram_addr = {2'b00, write_ptr};
        fifo_sram_d = sigmoid_data;
    end else if (fifo_read_en) begin
        fifo_sram_cen = 1'b0;
        fifo_sram_wen = 1'b1;
        fifo_sram_addr = {2'b00, read_ptr};
        fifo_sram_d = 32'b0;
    end
end

// =============================================================================
// 中断逻辑
// =============================================================================
// 在空->非空 或 非满->满 发生时给出单拍 irq
reg fifo_empty_reg;
reg fifo_full_reg;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        fifo_empty_reg <= 1'b1;
        fifo_full_reg <= 1'b0;
        irq_out <= 1'b0;
    end else begin
        // 延迟一拍用于边沿检测
        fifo_empty_reg <= fifo_empty;
        fifo_full_reg <= fifo_full;
        
        // 边沿触发中断
        if ((fifo_empty_reg && !fifo_empty) || (!fifo_full_reg && fifo_full)) begin
            irq_out <= 1'b1;
        end else begin
            irq_out <= 1'b0;
        end
    end
end

// =============================================================================
// 仿真统计（仅调试）
// =============================================================================

// synthesis translate_off
integer total_packets_received;
integer total_packets_sent;
integer overflow_events;
integer underflow_events;

initial begin
    total_packets_received = 0;
    total_packets_sent = 0;
    overflow_events = 0;
    underflow_events = 0;
end

always @(posedge clk) begin
    if (fifo_write_en) begin
        total_packets_received <= total_packets_received + 1;
    end
    
    if (fifo_read_en) begin
        total_packets_sent <= total_packets_sent + 1;
    end
    
    if (overflow_detected) begin
        overflow_events <= overflow_events + 1;
    end
    
    if (underflow_detected) begin
        underflow_events <= underflow_events + 1;
    end
    
    // 需要时可在这里打印周期统计
    if (total_packets_received % 100 == 0 && fifo_write_en) begin
    end
end

// 中断事件调试钩子
always @(posedge clk) begin
    if (irq_out) begin
    end
end
// synthesis translate_on

endmodule
