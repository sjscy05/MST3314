module pe_array (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [63:0] ifmap_data_bus,      // 8路数据缓冲输入
    input  wire [255:0] weight_data_bus,   // 权重总线
    input  wire [511:0] bias_data_bus,     // 偏置总线
    input  wire        batch_start,
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,
    output wire [2047:0] output_data_bus,
    output wire [255:0]  output_valid_bus,
    output wire [255:0]  pe_busy_bus,
    output wire [255:0]  pe_done_bus
);
    generate
    genvar p;
    for (p = 0; p < 256; p = p + 1) begin : PE_ARRAY_GEN
        // GROUP_ID 对应输出通道号（每通道8个PE）
        localparam GROUP_ID = p / 8;
        localparam PE_IN_GROUP = p % 8;   // 同一组内lane索引
        
        // 每个PE读取：本lane输入 + 本通道权重/偏置
        pe_core u_pe_core (
            .clk(clk),
            .rst_n(rst_n),
            .ifmap_data(ifmap_data_bus[PE_IN_GROUP*8+7:PE_IN_GROUP*8]),
            .weight_data(weight_data_bus[GROUP_ID*8+7:GROUP_ID*8]),
            .bias_data(bias_data_bus[GROUP_ID*16+15:GROUP_ID*16]),
            .start(batch_start),
            .quant_n(quant_n),
            .quant_m0(quant_m0),
            .output_data(output_data_bus[p*8+7:p*8]),
            .output_valid(output_valid_bus[p]),
            .output_ready(1'b1), // 本设计中写回端始终可接收
            .pe_busy(pe_busy_bus[p]),
            .pe_done(pe_done_bus[p])
        );
    end
    endgenerate
endmodule

