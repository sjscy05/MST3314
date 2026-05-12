// =============================================================================
// Input Distributor
// 功能：
// 1) 直接接收已在 testbench 完成重排的 8x20x7 输入流
// 2) 无内部缓存，按流顺序直写 Conv1 输入缓冲
// 3) 生成窗口组号 ifmap_group_sel 与组内地址 ifmap_addr
// =============================================================================

module input_distributor (
    // 全局控制
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,          // 拉高后开始一帧接收/分发流程

    // 上游输入流接口（8x20x7=1120 点，已重排）
    input  wire [7:0]  input_data,
    input  wire        input_valid,
    output reg         input_ready,    // 本模块可接收输入时为 1

    // 下游 Conv1 输入缓冲写口（8 组窗口）
    output reg  [7:0]  ifmap_data,
    output reg         ifmap_wr_en,
    output reg  [8:0]  ifmap_addr,     // 组内地址 0~139
    output reg  [2:0]  ifmap_group_sel,

    // 状态输出
    output reg         busy,
    output reg         frame_done,     // 一帧分发完成脉冲
    output reg         data_valid,     // 分发阶段输出数据有效
    output reg [2:0]   error_code
);

// 输入与窗口参数
localparam WINDOW_COUNT  = 8;
localparam WINDOW_ROWS   = 20;
localparam WINDOW_COLS   = 7;
localparam TOTAL_PIXELS  = WINDOW_COUNT * WINDOW_ROWS * WINDOW_COLS;
localparam TIMEOUT_LIMIT = 10000;

// 状态机定义
localparam IDLE        = 3'd0;
localparam RECEIVING   = 3'd1;
localparam COMPLETING  = 3'd2;
localparam WAIT_NEXT   = 3'd3;
localparam ERROR       = 3'd4;

reg [2:0] state, next_state;
reg [10:0] received_count;
reg [4:0] write_row;
reg [2:0] write_col;
reg [2:0] write_group;
reg [15:0] timeout_counter;

wire receive_last_beat;

assign receive_last_beat = (state == RECEIVING) && input_valid && input_ready && (received_count == TOTAL_PIXELS - 1);

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= IDLE;
    end else begin
        state <= next_state;
    end
end

always @(*) begin
    next_state = state;
    case (state)
        IDLE: begin
            if (start) begin
                next_state = RECEIVING;
            end
        end

        RECEIVING: begin
            if (receive_last_beat) begin
                next_state = COMPLETING;
            end else if (timeout_counter >= TIMEOUT_LIMIT) begin
                // 输入长时间中断，进入错误态
                next_state = ERROR;
            end
        end

        COMPLETING: begin
            next_state = WAIT_NEXT;
        end

        WAIT_NEXT: begin
            if (start) begin
                next_state = RECEIVING;
            end else begin
                next_state = IDLE;
            end
        end

        ERROR: begin
            if (!rst_n) begin
                next_state = IDLE;
            end
        end

        default: begin
            next_state = IDLE;
        end
    endcase
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        received_count <= 11'd0;
        write_row <= 5'd0;
        write_col <= 3'd0;
        write_group <= 3'd0;
        timeout_counter <= 16'd0;
    end else begin
        case (state)
            IDLE: begin
                received_count <= 11'd0;
                write_row <= 5'd0;
                write_col <= 3'd0;
                write_group <= 3'd0;
                timeout_counter <= 16'd0;
            end

            RECEIVING: begin
                if (input_valid && input_ready) begin
                    if (!receive_last_beat) begin
                        received_count <= received_count + 1'b1;

                        if (write_col == WINDOW_COLS - 1) begin
                            write_col <= 3'd0;
                            if (write_row == WINDOW_ROWS - 1) begin
                                write_row <= 5'd0;
                                write_group <= write_group + 1'b1;
                            end else begin
                                write_row <= write_row + 1'b1;
                            end
                        end else begin
                            write_col <= write_col + 1'b1;
                        end
                    end
                end

                if (input_valid) begin
                    timeout_counter <= 16'd0;
                end else if (input_ready) begin
                    timeout_counter <= timeout_counter + 1'b1;
                end
            end

            COMPLETING: begin
                received_count <= 11'd0;
                write_row <= 5'd0;
                write_col <= 3'd0;
                write_group <= 3'd0;
                timeout_counter <= 16'd0;
            end

            WAIT_NEXT: begin
                received_count <= 11'd0;
                write_row <= 5'd0;
                write_col <= 3'd0;
                write_group <= 3'd0;
                timeout_counter <= 16'd0;
            end

            ERROR: begin
                timeout_counter <= timeout_counter;
            end

            default: begin
                received_count <= 11'd0;
                write_row <= 5'd0;
                write_col <= 3'd0;
                write_group <= 3'd0;
                timeout_counter <= 16'd0;
            end
        endcase
    end
end

always @(*) begin
    // 默认输出
    input_ready = 1'b0;
    ifmap_wr_en = 1'b0;
    ifmap_addr = 9'd0;
    ifmap_group_sel = 3'd0;
    ifmap_data = 8'd0;
    data_valid = 1'b0;

    case (state)
        RECEIVING: begin
            input_ready = 1'b1;
            ifmap_wr_en = input_valid;
            ifmap_group_sel = write_group;
            ifmap_addr = (write_row * WINDOW_COLS) + write_col;
            ifmap_data = input_data;
            data_valid = input_valid;
        end

        default: begin
            input_ready = 1'b0;
        end
    endcase
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        busy <= 1'b0;
        frame_done <= 1'b0;
        error_code <= 3'b000;
    end else begin
        busy <= (state != IDLE);
        frame_done <= (state == COMPLETING);

        case (state)
            ERROR: begin
                // 目前仅使用 bit0 表示接收超时
                error_code <= 3'b001;
            end

            RECEIVING: begin
                if (timeout_counter >= TIMEOUT_LIMIT) begin
                    error_code <= 3'b001;
                end else begin
                    error_code <= 3'b000;
                end
            end

            default: begin
                error_code <= 3'b000;
            end
        endcase
    end
end

endmodule
