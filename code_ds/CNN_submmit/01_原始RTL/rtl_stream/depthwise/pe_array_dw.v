module pe_array_dw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [255:0]  ifmap_data_bus,
    input  wire [255:0]  weight_data_bus,
    input  wire [511:0] bias_data_bus,
    input  wire        mac_step,
    input  wire        batch_start,
    input  wire [3:0]  global_kn,
    input  wire [4:0]  channel_idx,
    input  wire [5:0]  output_point_idx,
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,
    output wire [255:0] output_data_bus,
    output wire [5:0]  output_point_idx_aligned,
    output wire [31:0]  output_valid_bus,
    output wire [31:0]  pe_busy_bus,
    output wire [31:0]  pe_done_bus
);
    // 说明:
    // - 32 路 PE 完全并行，每路处理一个输出通道
    // - ifmap/weight/bias 都按通道切片分发
    // - output_point_idx_aligned 取 ch0 的有效索引作为全局写回点位

    wire [31:0] point_idx_valid_flat;
    wire [191:0] point_idx_bus_flat;

    // 32 个 PE 对应 32 个输出通道，每个 PE 只处理自己的通道切片
    generate
    genvar ch;
    for (ch = 0; ch < 32; ch = ch + 1) begin : PE_ARRAY_GEN
        localparam [4:0] CHANNEL_ID_5B = ch;
        depthwise_pe_core u_pe_core (
            .clk              (clk),
            .rst_n            (rst_n),
            .ifmap_data       (ifmap_data_bus[ch*8+7:ch*8]),
            .weight_data      (weight_data_bus[ch*8+7:ch*8]),
            .bias_data        (bias_data_bus[ch*16+15:ch*16]),
            .mac_step         (mac_step),
            .start            (batch_start),
            .channel_id       (CHANNEL_ID_5B),
            .output_point_idx (output_point_idx),
            .global_kn        (global_kn),
            .quant_n          (quant_n),
            .quant_m0         (quant_m0),
            .output_data      (output_data_bus[ch*8+7:ch*8]),
            .output_point_idx_aligned (point_idx_bus_flat[ch*6+5:ch*6]),
            .output_valid     (output_valid_bus[ch]),
            .output_ready     (1'b1),
            .pe_busy          (pe_busy_bus[ch]),
            .pe_done          (pe_done_bus[ch])
        );
        assign point_idx_valid_flat[ch] = output_valid_bus[ch];
    end
    endgenerate

    assign output_point_idx_aligned = point_idx_valid_flat[0] ? point_idx_bus_flat[5:0] : output_point_idx;
endmodule

