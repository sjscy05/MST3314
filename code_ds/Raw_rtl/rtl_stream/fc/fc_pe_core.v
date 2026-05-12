// FC PE核心 — 4乘法器并行版
// 每周期处理4个输入元素: sum(ifmap[4k+i] * weight[4k+i], i=0..3)
// 72个MAC周期完成288维累加
module fc_pe_core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [31:0] ifmap_data,     // {d3, d2, d1, d0}
    input  wire [31:0] weight_data,    // {w3, w2, w1, w0}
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
    localparam MAC_COUNT = 72;  // 288 / 4
    localparam IDLE      = 2'b00;
    localparam MAC_ACCUM = 2'b01;
    localparam POST_PROC = 2'b10;
    localparam OUTPUT    = 2'b11;

    reg [1:0] state, next_state;
    reg signed [31:0] accumulator;
    reg [8:0]  mac_counter;
    reg signed [31:0] bias_extended;
    reg signed [31:0] relu_result;
    reg signed [47:0] quant_product;
    reg signed [31:0] quant_shifted;

    // 4 parallel multipliers
    wire signed [7:0] in0 = $signed(ifmap_data[ 7: 0]);
    wire signed [7:0] in1 = $signed(ifmap_data[15: 8]);
    wire signed [7:0] in2 = $signed(ifmap_data[23:16]);
    wire signed [7:0] in3 = $signed(ifmap_data[31:24]);

    wire signed [7:0] wt0 = $signed(weight_data[ 7: 0]);
    wire signed [7:0] wt1 = $signed(weight_data[15: 8]);
    wire signed [7:0] wt2 = $signed(weight_data[23:16]);
    wire signed [7:0] wt3 = $signed(weight_data[31:24]);

    wire signed [15:0] mul0 = in0 * wt0;
    wire signed [15:0] mul1 = in1 * wt1;
    wire signed [15:0] mul2 = in2 * wt2;
    wire signed [15:0] mul3 = in3 * wt3;

    wire signed [31:0] mac_sum = {{16{mul0[15]}}, mul0}
                                + {{16{mul1[15]}}, mul1}
                                + {{16{mul2[15]}}, mul2}
                                + {{16{mul3[15]}}, mul3};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    always @(*) begin
        next_state = state;
        case (state)
            IDLE:      if (start || mac_step) next_state = MAC_ACCUM;
            MAC_ACCUM: if (mac_counter == MAC_COUNT - 1) next_state = POST_PROC;
            POST_PROC: next_state = OUTPUT;
            OUTPUT:    if (output_ready) next_state = IDLE;
            default:   next_state = IDLE;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mac_counter  <= 9'b0;
            accumulator  <= 32'b0;
            output_valid <= 1'b0;
            output_data  <= 8'b0;
        end else begin
            output_valid <= 1'b0;

            case (state)
                IDLE: begin
                    if (start || mac_step) begin
                        accumulator <= mac_sum;
                        mac_counter <= 9'd1;
                    end else begin
                        mac_counter <= 9'b0;
                        accumulator <= 32'b0;
                    end
                end

                MAC_ACCUM: begin
                    if (mac_step) begin
                        accumulator <= $signed(accumulator) + mac_sum;
                        mac_counter <= mac_counter + 1;
                    end
                end

                POST_PROC: begin
                    bias_extended = $signed(accumulator) + $signed({{16{bias_data[15]}}, bias_data});
                    relu_result = bias_extended;
                    quant_product = $signed(relu_result) * $signed(quant_m0);
                    quant_shifted = quant_product >>> quant_n;
                    if (quant_shifted > 32'sd127)
                        output_data <= 8'sd127;
                    else if (quant_shifted < -32'sd128)
                        output_data <= -8'sd128;
                    else
                        output_data <= quant_shifted[7:0];
                end

                OUTPUT: begin
                    if (output_ready)
                        output_valid <= 1'b1;
                end
            endcase
        end
    end

    assign pe_busy = (state != IDLE);
    assign pe_done = (state == OUTPUT && output_valid);
endmodule
