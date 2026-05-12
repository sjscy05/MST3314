module bias_memory (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rd_en,
    input  wire [4:0]  rd_addr,
    output reg  [15:0] rd_data
);
    reg [15:0] bias_mem [0:31];

    initial begin
        $readmemh("bias_conv1.hex", bias_mem);
    end

    // 读端口
    always @(*) begin
        if (rd_en) begin
            rd_data = bias_mem[rd_addr];
        end else begin
            rd_data = 16'b0;
        end
    end
endmodule
