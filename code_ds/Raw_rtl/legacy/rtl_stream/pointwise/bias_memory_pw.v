module bias_memory_pw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rd_en,
    input  wire [4:0]  rd_addr,
    output reg  [15:0] rd_data,
    output wire [511:0] rd_data_all
);
    reg [15:0] bias_mem [0:31];

    initial begin
        $readmemh("bias_pointwise.hex", bias_mem);
    end

    always @(*) begin
        if (rd_en) begin
            rd_data = bias_mem[rd_addr];
        end else begin
            rd_data = 16'b0;
        end
    end

    genvar b;
    generate
    for (b = 0; b < 32; b = b + 1) begin : BIAS_ALL_GEN
        assign rd_data_all[b*16+15:b*16] = bias_mem[b];
    end
    endgenerate
endmodule
