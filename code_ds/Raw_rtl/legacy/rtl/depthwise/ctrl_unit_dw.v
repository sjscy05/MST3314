module ctrl_unit_dw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    output reg         mac_step,
    output reg         batch_start,
    output reg         batch_done,
    output reg         frame_done,
    output wire [3:0]  global_kn,
    output wire [4:0]  channel_idx,
    output wire [5:0]  output_point_idx,
    output reg         busy,
    output reg         ifmap_rd_en,
    output reg  [12:0] ifmap_addr
);
    // 时序角色:
    // 1) BATCH_START: 锁定当前输出点，并预装 tap0 地址
    // 2) MAC_RUN: 连续发 9 次 mac_step，驱动 PE 完成 3x3 累加
    // 3) POST_WAIT: 给 PE 后处理和输出有效留 2 拍缓冲
    // 4) BATCH_DONE: 点位+1，直到 36 个点完成

    // 控制节拍与第一层一致：
    // BATCH_START 打一个起始脉冲；MAC_RUN 连续输出 mac_step；
    // MAC 完成后等待 PE 后处理/输出，再推进点位。
    localparam IDLE        = 3'b000;
    localparam BATCH_START = 3'b001;
    localparam MAC_RUN     = 3'b010;
    localparam POST_WAIT   = 3'b011;
    localparam BATCH_DONE  = 3'b100;
    localparam FRAME_DONE  = 3'b101;

    reg [2:0] state, next_state;
    reg [3:0] tap_counter;   // 当前 tap 计数(0~8)
    reg       mac_started;   // MAC_RUN 首拍标记: 区分“消费 tap0”与后续拍
    reg       mac_batch_done;
    reg [1:0] post_wait_counter;
    reg [5:0] point_counter; // 输出点索引(0~35)
    reg [4:0] out_row;
    reg [1:0] out_col;
    reg [1:0] ker_row;
    reg [1:0] ker_col;
    reg [6:0] addr_calc;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            tap_counter <= 4'b0;
            mac_started <= 1'b0;
            mac_batch_done <= 1'b0;
            post_wait_counter <= 2'b0;
            point_counter <= 6'b0;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            batch_done <= 1'b0;
            frame_done <= 1'b0;
            busy <= 1'b0;
            ifmap_rd_en <= 1'b0;
            ifmap_addr <= 13'b0;
        end else begin
            state <= next_state;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            batch_done <= 1'b0;
            frame_done <= 1'b0;
            ifmap_rd_en <= 1'b0;

            case (state)
                IDLE: begin
                    // 空闲态清零所有计数器
                    busy <= 1'b0;
                    tap_counter <= 4'b0;
                    mac_started <= 1'b0;
                    mac_batch_done <= 1'b0;
                    post_wait_counter <= 2'b0;
                    point_counter <= 6'b0;
                end

                BATCH_START: begin
                    // 一个输出点开始前发出启动脉冲
                    busy <= 1'b1;
                    batch_start <= 1'b1;
                    ifmap_rd_en <= 1'b1;
                    tap_counter <= 4'b0;
                    mac_started <= 1'b0;
                    mac_batch_done <= 1'b0;
                    post_wait_counter <= 2'b0;

                    // 预装 tap0 地址: (out_row,out_col) 对应输入窗口左上角
                    out_row = point_counter >> 1;
                    out_col = point_counter[0];
                    addr_calc = out_row * 4 + out_col;
                    ifmap_addr <= {6'b0, addr_calc};
                end

                MAC_RUN: begin
                    // 3x3 depthwise kernel 共 9 次 MAC
                    busy <= 1'b1;
                    ifmap_rd_en <= 1'b1;
                    mac_step <= 1'b1;

                    // 输出点(row,col)对应输入窗口左上角。
                    // BATCH_START 已经预装 tap0；MAC_RUN 第一拍消费 tap0 并预装 tap1。
                    // 之后每拍消费当前 tap_counter，并在不是最后一拍时预装下一拍地址。
                    out_row = point_counter >> 1;
                    out_col = point_counter[0];
                    if (!mac_started) begin
                        mac_started <= 1'b1;
                        ker_row = 2'd0;
                        ker_col = 2'd0;
                        addr_calc = (out_row + ker_row) * 4 + (out_col + ker_col);
                        // 首拍后立即前推到 tap1 地址
                        ifmap_addr <= {6'b0, addr_calc + 7'd1};
                        tap_counter <= 4'd1;
                    end else if (tap_counter == 4'd8) begin
                        mac_batch_done <= 1'b1;
                        tap_counter <= 4'b0;
                    end else begin
                        // 前推下一 tap 地址，保持地址与 PE 消费相位一致
                        ker_row = (tap_counter + 1'b1) / 3;
                        ker_col = (tap_counter + 1'b1) % 3;
                        addr_calc = (out_row + ker_row) * 4 + (out_col + ker_col);
                        ifmap_addr <= {6'b0, addr_calc};
                        tap_counter <= tap_counter + 1;
                    end
                end

                POST_WAIT: begin
                    // 给 PE 的 POST_PROC/OUTPUT 两拍时间，保证写回仍使用当前点位索引
                    busy <= 1'b1;
                    post_wait_counter <= post_wait_counter + 1'b1;
                end

                BATCH_DONE: begin
                    // 当前输出点完成，推进点位
                    busy <= 1'b1;
                    batch_done <= 1'b1;
                    if (point_counter != 6'd35) begin
                        point_counter <= point_counter + 1;
                    end
                end

                FRAME_DONE: begin
                    // 当前帧全部输出完成
                    busy <= 1'b0;
                    frame_done <= 1'b1;
                end
            endcase
        end
    end

    always @(*) begin
        next_state = state;
        case (state)
            IDLE: begin
                if (start) begin
                    next_state = BATCH_START;
                end
            end

            BATCH_START: begin
                next_state = MAC_RUN;
            end

            MAC_RUN: begin
                if (mac_batch_done) begin
                    next_state = POST_WAIT;
                end
            end

            POST_WAIT: begin
                if (post_wait_counter == 2'd1) begin
                    next_state = BATCH_DONE;
                end
            end

            BATCH_DONE: begin
                if (point_counter == 6'd35) begin
                    next_state = FRAME_DONE;
                end else begin
                    next_state = BATCH_START;
                end
            end

            FRAME_DONE: begin
                next_state = IDLE;
            end

            default: begin
                next_state = IDLE;
            end
        endcase
    end

    assign global_kn = tap_counter;
    // 第二层在 PE 阵列内部并行展开通道维度，控制器固定输出 channel_idx=0
    assign channel_idx = 5'd0;
    assign output_point_idx = point_counter;
endmodule

