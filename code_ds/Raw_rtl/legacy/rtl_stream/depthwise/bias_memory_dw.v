module bias_memory_dw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rd_en,
    input  wire [4:0]  rd_addr,
    output reg  [15:0] rd_data
);
    // 偏置组织方式:
    // - 文件 Param_DWConv_Bias.txt 存放 32 个通道偏置
    // - rd_addr 直接使用通道号(0~31)
    reg [15:0] bias_mem [0:31];

    initial begin
        $readmemh("bias_depthwise.hex", bias_mem);
    end

    always @(*) begin
        if (rd_en) begin
            rd_data = bias_mem[rd_addr];
        end else begin
            rd_data = 16'b0;
        end
    end
endmodule
