// =============================================================================
// Flatten
// 输入：Pooling 输出的 288 点顺序流
// 输出：FC 输入缓冲写口（地址 0..287）
// 说明：数据值不变，仅做顺序透传和地址对齐
// =============================================================================

module flatten (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [7:0]  in_data,
    input  wire        in_valid,
    output reg  [10:0] in_addr,
    output reg  [7:0]  out_data,
    output reg         out_wr_en,
    output reg  [8:0]  out_addr,
    output reg         done
);

localparam TOTAL_INPUT  = 288;
localparam TOTAL_OUTPUT = 288;

reg [8:0] output_counter;
reg [8:0] input_counter;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        input_counter <= 9'b0;
        output_counter <= 9'b0;
        out_data <= 8'b0;
        out_wr_en <= 1'b0;
        out_addr <= 9'b0;
        done <= 1'b0;
        in_addr <= 11'b0;
    end else begin
        out_wr_en <= 1'b0;
        done <= 1'b0;

        if (in_valid) begin
            // 透传输入数据到 FC 输入缓冲
            out_data <= in_data;
            out_wr_en <= 1'b1;
            out_addr <= output_counter;

            if (output_counter == TOTAL_OUTPUT - 1) begin
                output_counter <= 9'b0;
                done <= 1'b1; // 单拍脉冲，表示本帧 flatten 完成
            end else begin
                output_counter <= output_counter + 1;
            end

            if (input_counter == TOTAL_INPUT - 1) begin
                input_counter <= 9'b0;
            end else begin
                input_counter <= input_counter + 1;
            end
            in_addr <= {2'b0, input_counter};
        end else begin
            in_addr <= {2'b0, input_counter};
        end
    end
end

endmodule
