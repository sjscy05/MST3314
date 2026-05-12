module pe_array_pw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [511:0] input_buffer_data_bus,
    input  wire [511:0] weight_data_bus,
    input  wire [15:0] bias_data,
    input  wire        mac_step,
    input  wire        batch_start,
    input  wire [4:0]  global_kn,
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,
    output wire [511:0] output_data_bus,
    output wire [63:0]  output_valid_bus,
    output wire [63:0]  pe_busy_bus,
    output wire [63:0]  pe_done_bus
);
    generate
    genvar p;
    for (p = 0; p < 64; p = p + 1) begin : PE_ARRAY_GEN
        localparam GROUP_ID = p / 32;
        localparam CHANNEL_ID = p % 32;

        pointwise_pe_core u_pe_core (
            .clk              (clk),
            .rst_n            (rst_n),
            .ifmap_data_bus   (input_buffer_data_bus[GROUP_ID*256+255:GROUP_ID*256]),
            .weight_data      (weight_data_bus[(GROUP_ID*32+CHANNEL_ID)*8+7:(GROUP_ID*32+CHANNEL_ID)*8]),
            .bias_data        (bias_data),
            .mac_step         (mac_step),
            .start            (batch_start),
            .quant_n          (quant_n),
            .quant_m0         (quant_m0),
            .output_data      (output_data_bus[p*8+7:p*8]),
            .output_valid     (output_valid_bus[p]),
            .output_ready     (1'b1),
            .pe_busy          (pe_busy_bus[p]),
            .pe_done          (pe_done_bus[p])
        );
    end
    endgenerate
endmodule

