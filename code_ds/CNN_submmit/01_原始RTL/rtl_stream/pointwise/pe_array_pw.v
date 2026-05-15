// 64-PE array — 双MAC版
// Group 0 (PEs 0-31): even spatial point
// Group 1 (PEs 32-63): odd spatial point
// 每PE每周期处理2个输入通道 (dual-MAC)
module pe_array_pw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [255:0] group0_ifmap_data,
    input  wire [255:0] group1_ifmap_data,
    input  wire [255:0] weight_data_bus_0,  // 32 channels even weights
    input  wire [255:0] weight_data_bus_1,  // 32 channels odd weights
    input  wire [511:0] bias_data_all,
    input  wire        mac_step,
    input  wire        batch_start,
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,
    output wire [511:0] output_data_bus,
    output wire [63:0]  output_valid_bus,
    output wire [63:0]  pe_busy_bus,
    output wire [63:0]  pe_done_bus
);
    generate
    genvar p;
    for (p = 0; p < 32; p = p + 1) begin : PE_GROUP0
        pointwise_pe_core u_pe_core (
            .clk(clk), .rst_n(rst_n),
            .ifmap_data_bus(group0_ifmap_data),
            .weight_data_0(weight_data_bus_0[p*8+7 : p*8]),
            .weight_data_1(weight_data_bus_1[p*8+7 : p*8]),
            .bias_data(bias_data_all[p*16+15 : p*16]),
            .mac_step(mac_step), .start(batch_start),
            .quant_n(quant_n), .quant_m0(quant_m0),
            .output_data(output_data_bus[p*8+7 : p*8]),
            .output_valid(output_valid_bus[p]),
            .output_ready(1'b1),
            .pe_busy(pe_busy_bus[p]),
            .pe_done(pe_done_bus[p])
        );
    end
    for (p = 0; p < 32; p = p + 1) begin : PE_GROUP1
        pointwise_pe_core u_pe_core (
            .clk(clk), .rst_n(rst_n),
            .ifmap_data_bus(group1_ifmap_data),
            .weight_data_0(weight_data_bus_0[p*8+7 : p*8]),
            .weight_data_1(weight_data_bus_1[p*8+7 : p*8]),
            .bias_data(bias_data_all[p*16+15 : p*16]),
            .mac_step(mac_step), .start(batch_start),
            .quant_n(quant_n), .quant_m0(quant_m0),
            .output_data(output_data_bus[(32+p)*8+7 : (32+p)*8]),
            .output_valid(output_valid_bus[32+p]),
            .output_ready(1'b1),
            .pe_busy(pe_busy_bus[32+p]),
            .pe_done(pe_done_bus[32+p])
        );
    end
    endgenerate
endmodule
