// FC单PE核心
// 计算：288次MAC -> 加bias -> 量化(INT32->INT8) -> 单字节输出
module fc_pe_core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [7:0]  ifmap_data,
    input  wire [7:0]  weight_data,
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
    localparam MAC_COUNT = 288;
    localparam IDLE      = 2'b00;
    localparam MAC_ACCUM = 2'b01;
    localparam POST_PROC = 2'b10;
    localparam OUTPUT    = 2'b11;

    reg [1:0] state, next_state;
    reg signed [31:0] accumulator;
    reg [8:0]  mac_counter;
    reg signed [31:0] bias_extended;
    reg signed [31:0] relu_result; // FC层不做ReLU，此处仅沿用变量名
    reg signed [47:0] quant_product;
    reg signed [31:0] quant_shifted;

    wire [15:0] mul_result;
    assign mul_result = $signed(ifmap_data) * $signed(weight_data);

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
                if (start || mac_step) begin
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

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mac_counter <= 9'b0;
            accumulator <= 32'b0;
            output_valid <= 1'b0;
            output_data <= 8'b0;
        end else begin
            output_valid <= 1'b0;

            case (state)
                IDLE: begin
                    // 修复点：首个有效mac_step时直接采入第一项，避免丢首拍
                    if (mac_step) begin
                        accumulator <= $signed({{16{mul_result[15]}}, mul_result});
                        mac_counter <= 9'd1;
                    end else begin
                        mac_counter <= 9'b0;
                        accumulator <= 32'b0;
                    end
                end

                MAC_ACCUM: begin
                    if (mac_step) begin
                        accumulator <= $signed(accumulator) + $signed({{16{mul_result[15]}}, mul_result});
                        mac_counter <= mac_counter + 1;
                    end
                end

                POST_PROC: begin
                    // 量化公式：out = saturate(((acc+bias)*m0) >>> n)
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
                    if (output_ready) begin
                        output_valid <= 1'b1;
                    end
                end
            endcase
        end
    end

    assign pe_busy = (state != IDLE);
    assign pe_done = (state == OUTPUT && output_valid);
endmodule

