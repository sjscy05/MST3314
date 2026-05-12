// FC偏置存储
// bias_mem[0]/bias_mem[1]分别对应两个输出神经元
module bias_memory_fc (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rd_en,
    input  wire        rd_addr,
    output reg  [15:0] rd_data
);
    reg [15:0] bias_mem [0:1];

    initial begin
        $readmemh("bias_fc.hex", bias_mem);
    end

    always @(*) begin
        if (rd_en) begin
            rd_data = bias_mem[rd_addr];
        end else begin
            rd_data = 16'b0;
        end
    end
endmodule
