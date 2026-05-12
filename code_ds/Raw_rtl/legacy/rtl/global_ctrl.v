// =============================================================================
// Global Controller
// 功能：
// 1) 管理顶层流水阶段顺序：Input -> Conv1 -> DW -> PW -> FC
// 2) 产生各层 start 单拍脉冲
// 3) 汇总各阶段 done，并给出 data_ready 与缓冲切换脉冲
// =============================================================================

module global_ctrl (
    // 全局信号
    input  wire        clk,
    input  wire        rst_n,
    
    // 输入状态
    input  wire        start,                        // 启动一帧
    input  wire        config_done,                  // 参数加载完成
    input  wire        input_distributor_frame_done, // 输入分发完成
    input  wire        conv1_frame_done,
    input  wire        depthwise_frame_done,
    input  wire        pointwise_frame_done,
    input  wire        fc_frame_done,
    
    // 各阶段启动脉冲
    output reg         conv1_start,
    output reg         depthwise_start,
    output reg         pointwise_start,
    output reg         fc_start,
    
    // 对应阶段完成时输出切换脉冲
    output reg         buf_switch_conv1,
    output reg         buf_switch_depthwise,
    output reg         buf_switch_pointwise,
    output reg         buf_switch_fc,
    
    // 全局状态输出
    output reg         data_ready,                  // 可接收输入数据
    output reg [2:0]   error_state                  // 预留错误编码
);

// =============================================================================
// 状态定义（流水发射）
// =============================================================================
localparam IDLE    = 2'b00;
localparam WAIT_IN = 2'b01;
localparam RUNNING = 2'b10;

reg [1:0] state, next_state;
reg [11:0] pipeline_cycle_counter;
reg        dw_start_issued;
reg        pw_start_issued;

// =============================================================================
// 内部寄存器
// =============================================================================
reg [2:0] frame_counter;      // 统计已完成帧数
reg       conv1_done_reg;
reg       depthwise_done_reg;
reg       pointwise_done_reg;
reg       fc_done_reg;
reg       input_distributor_done_reg;

// =============================================================================
// 状态机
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
            if (start && config_done) begin
                next_state = WAIT_IN;
            end
        end

        WAIT_IN: begin
            if (input_distributor_frame_done) begin
                next_state = RUNNING;
            end
        end

        RUNNING: begin
            if (fc_frame_done) begin
                next_state = IDLE;
            end
        end

        default: begin
            next_state = IDLE;
        end
    endcase
end

// =============================================================================
// 输出信号生成
// =============================================================================

// 时序寄存：默认拉低所有 start 脉冲，仅在状态切换点打一拍
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        conv1_start <= 1'b0;
        depthwise_start <= 1'b0;
        pointwise_start <= 1'b0;
        fc_start <= 1'b0;
        data_ready <= 1'b0;
        error_state <= 3'b0;
        pipeline_cycle_counter <= 12'b0;
        dw_start_issued <= 1'b0;
        pw_start_issued <= 1'b0;
    end else begin
        // 默认值（单拍脉冲信号）
        conv1_start <= 1'b0;
        depthwise_start <= 1'b0;
        pointwise_start <= 1'b0;
        fc_start <= 1'b0;
        data_ready <= 1'b0;
        
        if (state == IDLE) begin
            error_state <= 3'b0;
        end

        // 运行期计数，用于流水发射后级
        if (state == RUNNING) begin
            pipeline_cycle_counter <= pipeline_cycle_counter + 1'b1;
        end else begin
            pipeline_cycle_counter <= 12'b0;
        end
        
        case (state)
            IDLE: begin
                // 输出相关说明
                dw_start_issued <= 1'b0;
                pw_start_issued <= 1'b0;
            end
            
            WAIT_IN: begin
                // 允许 input_distributor 持续写入 300 点输入
                data_ready <= 1'b1;
            end

            RUNNING: begin
                // Conv1 在输入分发完成后立即启动
                if (pipeline_cycle_counter == 12'd0) begin
                    conv1_start <= 1'b1;
                end

                // 安全发射：等待 Conv1 完成后再启动 Depthwise
                if (!dw_start_issued && conv1_frame_done) begin
                    depthwise_start <= 1'b1;
                    dw_start_issued <= 1'b1;
                end

                // 安全发射：等待 Depthwise 完成后再启动 Pointwise
                if (!pw_start_issued && depthwise_frame_done) begin
                    pointwise_start <= 1'b1;
                    pw_start_issued <= 1'b1;
                end
            end
            
        endcase

        // 保持兼容：pointwise完成时仍给出fc_start脉冲（顶层当前未使用）
        if (pointwise_frame_done) begin
            fc_start <= 1'b1;
        end
    end
end

// 各级完成时生成对应 buffer switch 脉冲
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        buf_switch_conv1 <= 1'b0;
        buf_switch_depthwise <= 1'b0;
        buf_switch_pointwise <= 1'b0;
        buf_switch_fc <= 1'b0;
    end else begin
        // 默认低电平，避免多拍
        buf_switch_conv1 <= 1'b0;
        buf_switch_depthwise <= 1'b0;
        buf_switch_pointwise <= 1'b0;
        buf_switch_fc <= 1'b0;
        
        if (conv1_frame_done) begin
            buf_switch_conv1 <= 1'b1;
        end
        
        if (depthwise_frame_done) begin
            buf_switch_depthwise <= 1'b1;
        end
        
        if (pointwise_frame_done) begin
            buf_switch_pointwise <= 1'b1;
        end
        
        if (fc_frame_done) begin
            buf_switch_fc <= 1'b1;
        end
    end
end

// 边沿寄存与帧计数（调试用途）
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        frame_counter <= 3'b0;
        conv1_done_reg <= 1'b0;
        depthwise_done_reg <= 1'b0;
        pointwise_done_reg <= 1'b0;
        fc_done_reg <= 1'b0;
        input_distributor_done_reg <= 1'b0;
    end else begin
        conv1_done_reg <= conv1_frame_done;
        depthwise_done_reg <= depthwise_frame_done;
        pointwise_done_reg <= pointwise_frame_done;
        fc_done_reg <= fc_frame_done;
        input_distributor_done_reg <= input_distributor_frame_done;
        
        // 统计已完成帧数
        if (fc_frame_done && !fc_done_reg) begin
            if (frame_counter == 3'b111) begin
                frame_counter <= 3'b0;
            end else begin
                frame_counter <= frame_counter + 1;
            end
        end
    end
end

// =============================================================================
// 调试统计
// =============================================================================

// synthesis translate_off
integer total_frames_processed;
initial total_frames_processed = 0;

always @(posedge clk) begin
    if (fc_frame_done && !fc_done_reg) begin
        total_frames_processed <= total_frames_processed + 1;
    end
    
    if (input_distributor_frame_done && !input_distributor_done_reg) begin
    end
end

// 状态变化调试钩子
always @(posedge clk) begin
    if (state != next_state) begin
    end
end

// 状态名称辅助函数
function [127:0] state_to_string;
    input [1:0] s;
    case (s)
        IDLE:               state_to_string = "IDLE";
        WAIT_IN:            state_to_string = "WAIT_IN";
        RUNNING:            state_to_string = "RUNNING";
        default:            state_to_string = "UNKNOWN";
    endcase
endfunction
// synthesis translate_on

endmodule
