module depthwise_pe_core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [7:0]  ifmap_data,
    input  wire [7:0]  weight_data,
    input  wire [15:0] bias_data,
    input  wire        mac_step,
    input  wire        start,
    input  wire [4:0]  channel_id,
    input  wire [5:0]  output_point_idx,
    input  wire [3:0]  global_kn,
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,
    output reg  [7:0]  output_data,
    output reg  [5:0]  output_point_idx_aligned,
    output reg         output_valid,
    input  wire        output_ready,
    output wire        pe_busy,
    output wire        pe_done
);
    // 单个 depthwise PE 的处理流程：
    // IDLE -> 9 拍 MAC -> 后处理 -> 输出
    localparam MAC_COUNT = 9;
    localparam IDLE      = 2'b00;
    localparam MAC_ACCUM = 2'b01;
    localparam POST_PROC = 2'b10;
    localparam OUTPUT    = 2'b11;

    reg [1:0] state, next_state;
    reg [31:0] accumulator;            // 9 tap 累加结果
    reg [3:0]  mac_counter;            // 有效 MAC 计数(0~8)
    reg [5:0]  point_idx_latched;
    reg [7:0]  output_fifo_data;
    // 对输入/权重做一拍锁存，避免组合读口与控制步进同拍抖动
    reg [7:0]  ifmap_data_latched;
    reg [7:0]  weight_data_latched;
    reg signed [31:0] bias_extended;
    reg signed [31:0] post_bias_result;
    reg signed [47:0] quant_product;
    reg signed [31:0] quant_shifted;

    wire signed [15:0] mul_result;
    wire signed [31:0] mul_extended;

    // MAC 使用锁存后的稳定操作数
    assign mul_result = $signed(ifmap_data_latched) * $signed(weight_data_latched);
    assign mul_extended = $signed({{16{mul_result[15]}}, mul_result});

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
                    next_state = MAC_ACCUM;
                end
            end

            MAC_ACCUM: begin
                if (mac_counter == MAC_COUNT - 1 && mac_step) begin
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

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mac_counter <= 4'b0;
            accumulator <= 32'b0;
            output_fifo_data <= 8'b0;
            point_idx_latched <= 6'b0;
            output_point_idx_aligned <= 6'b0;
            output_valid <= 1'b0;
            output_data <= 8'b0;
            ifmap_data_latched <= 8'b0;
            weight_data_latched <= 8'b0;
        end else begin
            output_valid <= 1'b0;

            // 每拍更新锁存值，MAC_ACCUM 中只在 mac_step 高时消费
            ifmap_data_latched <= ifmap_data;
            weight_data_latched <= weight_data;

            case (state)
                IDLE: begin
                    mac_counter <= 4'b0;
                    accumulator <= 32'b0;
                    // 每个输出点开始时锁存当前点位索引，供写回对齐使用
                    if (start) begin
                        point_idx_latched <= output_point_idx;
                    end
                end

                MAC_ACCUM: begin
                    if (mac_step) begin
                        accumulator <= accumulator + mul_extended;
                        mac_counter <= mac_counter + 1;
                    end
                end

                POST_PROC: begin
                    // 累加 -> 偏置 -> ReLU -> 量化
                    bias_extended = $signed(accumulator) + $signed({{16{bias_data[15]}}, bias_data});
                    if (bias_extended[31])
                        post_bias_result = 32'sd0;
                    else
                        post_bias_result = bias_extended;
                    quant_product = $signed(post_bias_result) * $signed(quant_m0);
                    quant_shifted = quant_product >>> quant_n;
                    if (quant_shifted > 32'sd127)
                        output_fifo_data <= 8'sd127;
                    else if (quant_shifted < -32'sd128)
                        output_fifo_data <= -8'sd128;
                    else
                        output_fifo_data <= quant_shifted[7:0];
                end

                OUTPUT: begin
                    if (output_ready) begin
                        // 输出数据和点位索引在同拍给出
                        output_data <= output_fifo_data;
                        output_point_idx_aligned <= point_idx_latched;
                        output_valid <= 1'b1;
                    end
                end
            endcase
        end
    end

    assign pe_busy = (state != IDLE);
    assign pe_done = output_valid;
endmodule

