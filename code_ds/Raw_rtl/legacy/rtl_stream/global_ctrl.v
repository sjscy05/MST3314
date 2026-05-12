// =============================================================================
// Global Controller — 层间流水线版
// Conv1 完成 2 批后即启动 DW；DW 完成 2 点后即启动 PW
// FC 由 pool_flatten_done 直接驱动（在 cnn_top 中连接）
// =============================================================================

module global_ctrl (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire        config_done,
    input  wire        input_distributor_frame_done,
    input  wire        conv1_frame_done,
    input  wire        depthwise_frame_done,
    input  wire        pointwise_frame_done,
    input  wire        fc_frame_done,

    // 层间流水线进度信号
    input  wire [3:0]  conv1_progress,    // Conv1 已完成写入批次 (0-10)
    input  wire [5:0]  dw_progress,       // DW 已完成处理点数 (0-36)

    output reg         conv1_start,
    output reg         depthwise_start,
    output reg         pointwise_start,
    output reg         fc_start,

    output reg         buf_switch_conv1,
    output reg         buf_switch_depthwise,
    output reg         buf_switch_pointwise,
    output reg         buf_switch_fc,

    output reg         data_ready,
    output reg [2:0]   error_state
);

localparam IDLE      = 3'b000;
localparam WAIT_IN   = 3'b001;
localparam RUN_PIPE  = 3'b010;  // Conv1/DW/PW 可重叠执行
localparam WAIT_FC   = 3'b011;

reg [2:0] state, next_state;

reg dw_started;   // DW 已发送 start 脉冲
reg pw_started;   // PW 已发送 start 脉冲

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) state <= IDLE;
    else        state <= next_state;
end

always @(*) begin
    next_state = state;
    case (state)
        IDLE:     if (start && config_done)           next_state = WAIT_IN;
        WAIT_IN:  if (input_distributor_frame_done)   next_state = RUN_PIPE;
        RUN_PIPE: if (pointwise_frame_done)           next_state = WAIT_FC;
        WAIT_FC:  if (fc_frame_done)                  next_state = IDLE;
        default:  next_state = IDLE;
    endcase
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        conv1_start     <= 1'b0;
        depthwise_start <= 1'b0;
        pointwise_start <= 1'b0;
        fc_start        <= 1'b0;
        data_ready      <= 1'b0;
        error_state     <= 3'b0;
        dw_started      <= 1'b0;
        pw_started      <= 1'b0;
    end else begin
        conv1_start     <= 1'b0;
        depthwise_start <= 1'b0;
        pointwise_start <= 1'b0;
        fc_start        <= 1'b0;
        data_ready      <= 1'b0;

        case (state)
            WAIT_IN: data_ready <= 1'b1;

            RUN_PIPE: begin
                // DW：Conv1 完成第一个超级批次后启动（DW内部还会按点位逐一检查）
                if (!dw_started && conv1_progress >= 4'd2) begin
                    depthwise_start <= 1'b1;
                    dw_started      <= 1'b1;
                end
                // PW：DW 完成 2 个空间点后启动
                if (!pw_started && dw_progress >= 6'd2) begin
                    pointwise_start <= 1'b1;
                    pw_started      <= 1'b1;
                end
            end

            default: ;
        endcase

        // Conv1 启动：输入分发完成的精确时刻
        if (state == WAIT_IN && input_distributor_frame_done)
            conv1_start <= 1'b1;

        // FC 启动由 cnn_top 中 pool_flatten_done 直接连接
        if (pointwise_frame_done)
            fc_start <= 1'b1;

        // 新帧开始时复位跟踪标志
        if (state == IDLE && start) begin
            dw_started <= 1'b0;
            pw_started <= 1'b0;
        end
    end
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        buf_switch_conv1     <= 1'b0;
        buf_switch_depthwise <= 1'b0;
        buf_switch_pointwise <= 1'b0;
        buf_switch_fc        <= 1'b0;
    end else begin
        buf_switch_conv1     <= conv1_frame_done;
        buf_switch_depthwise <= depthwise_frame_done;
        buf_switch_pointwise <= pointwise_frame_done;
        buf_switch_fc        <= fc_frame_done;
    end
end

endmodule
