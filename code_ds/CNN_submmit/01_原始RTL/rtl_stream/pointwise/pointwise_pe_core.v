// Pointwise PE核心 — 双MAC版
// 每周期处理2个输入通道: ifmap[2k]*weight[2k] + ifmap[2k+1]*weight[2k+1]
// 16个MAC周期完成32通道累加
module pointwise_pe_core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [255:0] ifmap_data_bus,
    input  wire [7:0]  weight_data_0,    // even-channel weight
    input  wire [7:0]  weight_data_1,    // odd-channel weight
    input  wire [15:0] bias_data,
    input  wire        mac_step,
    input  wire        start,
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,
    output reg  [7:0]  output_data,
    output reg         output_valid,
    input  wire        output_ready,
    output wire        pe_busy,
    output wire        pe_done
);
    localparam MAC_COUNT = 16;
    localparam IDLE      = 2'b00;
    localparam MAC_ACCUM = 2'b01;
    localparam POST_PROC = 2'b10;

    reg [1:0] state, next_state;
    reg [31:0] accumulator;
    reg [4:0]  mac_counter;  // 0-15
    reg signed [31:0] bias_extended;
    reg signed [31:0] relu_result;
    reg signed [47:0] quant_product;
    reg signed [31:0] quant_shifted;

    // mac_counter = pair index k (0–15): bytes [16k+7:16k] and [16k+15:16k+8]
    // 用可变切片替代深层 case-MUX，减轻综合器 MUX-chain pass（如 ZenSyn）崩溃风险
    wire [8:0] ifmap_lane_base = {mac_counter, 4'b0}; // mac_counter * 16

    wire [7:0] ifmap_even = ifmap_data_bus[ifmap_lane_base +: 8];
    wire [7:0] ifmap_odd  = ifmap_data_bus[ifmap_lane_base + 9'd8 +: 8];

    wire [15:0] mul_result_0;
    wire [31:0] mul_extended_0;
    wire [15:0] mul_result_1;
    wire [31:0] mul_extended_1;

    assign mul_result_0   = $signed(ifmap_even) * $signed(weight_data_0);
    assign mul_extended_0 = {{16{mul_result_0[15]}}, mul_result_0};
    assign mul_result_1   = $signed(ifmap_odd)  * $signed(weight_data_1);
    assign mul_extended_1 = {{16{mul_result_1[15]}}, mul_result_1};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    always @(*) begin
        next_state = state;
        case (state)
            IDLE:      if (start) next_state = MAC_ACCUM;
            MAC_ACCUM: if (mac_counter == MAC_COUNT - 1 && mac_step) next_state = POST_PROC;
            POST_PROC: next_state = IDLE;
            default:   next_state = IDLE;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mac_counter  <= 5'b0;
            accumulator  <= 32'b0;
            output_valid <= 1'b0;
            output_data  <= 8'b0;
        end else begin
            output_valid <= 1'b0;

            case (state)
                IDLE: begin
                    mac_counter <= 5'b0;
                    accumulator <= 32'b0;
                end

                MAC_ACCUM: begin
                    if (mac_step) begin
                        accumulator <= accumulator + mul_extended_0 + mul_extended_1;
                        mac_counter <= mac_counter + 1;
                    end
                end

                POST_PROC: begin
                    bias_extended = $signed(accumulator) + $signed({{16{bias_data[15]}}, bias_data});
                    // Activation3: ReLU after Pointwise Conv
                    if (bias_extended < 0)
                        relu_result = 32'sd0;
                    else
                        relu_result = bias_extended;
                    quant_product = $signed(relu_result) * $signed(quant_m0);
                    quant_shifted = quant_product >>> quant_n;
                    if (quant_shifted > 32'sd127)
                        output_data <= 8'sd127;
                    else if (quant_shifted < -32'sd128)
                        output_data <= -8'sd128;
                    else
                        output_data <= quant_shifted[7:0];
                    output_valid <= 1'b1;
                end
            endcase
        end
    end

    assign pe_busy = (state != IDLE);
    assign pe_done = (state == POST_PROC);
endmodule
