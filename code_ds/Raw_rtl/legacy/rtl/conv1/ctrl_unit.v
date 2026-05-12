module ctrl_unit (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    output reg         mac_step,
    output reg         batch_start,
    output reg         frame_done,
    output reg  [6:0]  global_kn,
    output reg  [6:0]  batch_count,
    output reg         busy
);
    // 状态定义
    localparam IDLE        = 2'b00;
    localparam BATCH_START = 2'b01;
    localparam MAC_RUN     = 2'b10;
    localparam BATCH_DONE  = 2'b11;
    
    // 时序参数
    localparam MAC_PER_POINT = 77;       // 卷积核大小
    localparam NUM_BATCHES   = 10;       // 每批8个点，总80点
    localparam MAC_CYCLES    = MAC_PER_POINT; // MAC阶段拍数（每拍1次乘加）
    
    reg [1:0] state, next_state;
    reg [6:0] batch_counter;            // 批次计数器
    reg [6:0] mac_cycle_counter;        // 当前批次内的MAC拍计数
    
    // 状态跳转
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            batch_counter <= 7'b0;
            mac_cycle_counter <= 7'b0;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            frame_done <= 1'b0;
            global_kn <= 7'b0;
            batch_count <= 7'b0;
            busy <= 1'b0;
        end else begin
            state <= next_state;
            
            // 默认输出
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            frame_done <= 1'b0;
            
            // 基于当前状态的控制逻辑
            case (state)
                IDLE: begin
                    busy <= 1'b0;
                    batch_counter <= 7'b0;
                    mac_cycle_counter <= 7'b0;
                    global_kn <= 7'b0;
                    batch_count <= 7'b0;
                end
                
                BATCH_START: begin
                    busy <= 1'b1;
                    batch_start <= 1'b1;          // 在批次开始时拉高脉冲
                    batch_count <= batch_counter; // 输出当前批次编号
                    mac_cycle_counter <= 7'b0;    // 批次开始时清零MAC计数
                    global_kn <= 7'b0;            // 复位卷积核索引
                end
                
                MAC_RUN: begin
                    busy <= 1'b1;
                    if (mac_cycle_counter < MAC_CYCLES) begin
                        mac_step <= 1'b1;                     // 本拍触发一次MAC
                        mac_cycle_counter <= mac_cycle_counter + 1;
                        // 与 MAC 计数同步，确保首拍从 kn=0 开始
                        global_kn <= mac_cycle_counter;
                    end
                end
                
                BATCH_DONE: begin
                    busy <= 1'b1;
                    // 最后一批结束后拉高 frame_done 脉冲
                    if (batch_counter == NUM_BATCHES-1) begin
                        frame_done <= 1'b1;
                    end
                    batch_counter <= batch_counter + 1; // 批次计数器加一
                end
                
                default: begin
                    busy <= 1'b0;
                end
            endcase
        end
    end
    
    // 下一状态组合逻辑
    always @(*) begin
        next_state = state;
        case (state)
            IDLE: begin
                if (start) begin
                    next_state = BATCH_START;
                end
            end
            
            BATCH_START: begin
                next_state = MAC_RUN;  // BATCH_START 仅持续1拍
            end
            
            MAC_RUN: begin
                if (mac_cycle_counter == MAC_CYCLES) begin
                    next_state = BATCH_DONE;
                end
            end
            
            BATCH_DONE: begin
                if (batch_counter < NUM_BATCHES-1) begin  // 还有批次未完成
                    next_state = BATCH_START;
                end else begin  // 所有批次完成
                    next_state = IDLE;
                end
            end
            
            default: begin
                next_state = IDLE;
            end
        endcase
    end
    
    // 调试统计：记录累计触发了多少次 mac_step
    // synthesis translate_off
    integer mac_operations_total = 0;
    always @(posedge clk) begin
        if (mac_step) begin
            mac_operations_total <= mac_operations_total + 1;
        end
    end
    // synthesis translate_on
    
endmodule

