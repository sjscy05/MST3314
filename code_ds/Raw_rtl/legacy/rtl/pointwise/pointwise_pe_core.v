// Pointwise单PE核心
// 输入：32通道打包数据(256bit) + 当前输出通道权重
// 计算：32次MAC -> 加bias -> 量化(INT8)
module pointwise_pe_core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [255:0] ifmap_data_bus,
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
    localparam MAC_COUNT = 32;
    localparam IDLE      = 2'b00;
    localparam MAC_ACCUM = 2'b01;
    localparam POST_PROC = 2'b10;
    localparam OUTPUT    = 2'b11;

    reg [1:0] state, next_state;
    reg [31:0] accumulator;
    reg [4:0]  mac_counter;
    reg        output_fifo_wr;
    reg [7:0]  output_fifo_data;
    reg signed [31:0] bias_extended;
    reg signed [31:0] relu_result;
    reg signed [47:0] quant_product;
    reg signed [31:0] quant_shifted;
    reg [7:0]  current_ifmap; // 由mac_counter选择当前通道输入

    wire [15:0] mul_result;
    wire [31:0] mul_extended;
    assign mul_result = $signed(current_ifmap) * $signed(weight_data);
    assign mul_extended = $signed({{16{mul_result[15]}}, mul_result});

    always @(*) begin
        // 依据mac_counter从打包总线中取出当前通道数据
        case (mac_counter)
            5'd0:  current_ifmap = ifmap_data_bus[7:0];
            5'd1:  current_ifmap = ifmap_data_bus[15:8];
            5'd2:  current_ifmap = ifmap_data_bus[23:16];
            5'd3:  current_ifmap = ifmap_data_bus[31:24];
            5'd4:  current_ifmap = ifmap_data_bus[39:32];
            5'd5:  current_ifmap = ifmap_data_bus[47:40];
            5'd6:  current_ifmap = ifmap_data_bus[55:48];
            5'd7:  current_ifmap = ifmap_data_bus[63:56];
            5'd8:  current_ifmap = ifmap_data_bus[71:64];
            5'd9:  current_ifmap = ifmap_data_bus[79:72];
            5'd10: current_ifmap = ifmap_data_bus[87:80];
            5'd11: current_ifmap = ifmap_data_bus[95:88];
            5'd12: current_ifmap = ifmap_data_bus[103:96];
            5'd13: current_ifmap = ifmap_data_bus[111:104];
            5'd14: current_ifmap = ifmap_data_bus[119:112];
            5'd15: current_ifmap = ifmap_data_bus[127:120];
            5'd16: current_ifmap = ifmap_data_bus[135:128];
            5'd17: current_ifmap = ifmap_data_bus[143:136];
            5'd18: current_ifmap = ifmap_data_bus[151:144];
            5'd19: current_ifmap = ifmap_data_bus[159:152];
            5'd20: current_ifmap = ifmap_data_bus[167:160];
            5'd21: current_ifmap = ifmap_data_bus[175:168];
            5'd22: current_ifmap = ifmap_data_bus[183:176];
            5'd23: current_ifmap = ifmap_data_bus[191:184];
            5'd24: current_ifmap = ifmap_data_bus[199:192];
            5'd25: current_ifmap = ifmap_data_bus[207:200];
            5'd26: current_ifmap = ifmap_data_bus[215:208];
            5'd27: current_ifmap = ifmap_data_bus[223:216];
            5'd28: current_ifmap = ifmap_data_bus[231:224];
            5'd29: current_ifmap = ifmap_data_bus[239:232];
            5'd30: current_ifmap = ifmap_data_bus[247:240];
            default: current_ifmap = ifmap_data_bus[255:248];
        endcase
    end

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
                next_state = IDLE;
            end

            default: begin
                next_state = IDLE;
            end
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mac_counter <= 5'b0;
            accumulator <= 32'b0;
            output_fifo_wr <= 1'b0;
            output_fifo_data <= 8'b0;
            output_valid <= 1'b0;
            output_data <= 8'b0;
        end else begin
            output_fifo_wr <= 1'b0;
            output_valid <= 1'b0;

            case (state)
                IDLE: begin
                    mac_counter <= 5'b0;
                    // 首拍在start时直接纳入累加，避免丢第0通道
                    if (start) begin
                        accumulator <= mul_extended;
                        mac_counter <= 5'b1;
                    end else begin
                        accumulator <= 32'b0;
                    end
                end

                MAC_ACCUM: begin
                    if (mac_step) begin
                        accumulator <= accumulator + mul_extended;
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
                        output_fifo_data <= 8'sd127;
                    else if (quant_shifted < -32'sd128)
                        output_fifo_data <= -8'sd128;
                    else
                        output_fifo_data <= quant_shifted[7:0];
                    output_fifo_wr <= 1'b1;
                end

                OUTPUT: begin
                    output_data <= output_fifo_data;
                    output_valid <= 1'b1;
                end
            endcase
        end
    end

    assign pe_busy = (state != IDLE);
    assign pe_done = (state == OUTPUT && output_valid);
endmodule

