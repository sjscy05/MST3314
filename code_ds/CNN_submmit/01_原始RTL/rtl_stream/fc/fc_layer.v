// =============================================================================
// FC顶层 — 双PE × 4-MAC版
// 两个PE同时计算两个神经元，每PE每周期4次乘加
// 72 MAC周期完成288维点积
// =============================================================================

module fc_layer (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,

    input  wire [255:0] ifmap_data_wide,
    input  wire        ifmap_wr_en,
    input  wire [3:0]  ifmap_pool_idx,

    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,

    output reg  [15:0] out_data,
    output reg         out_valid,

    output wire        busy,
    output wire        frame_done
);

// =========================================================================
// Control
// =========================================================================
wire        ctrl_mac_step;
wire        ctrl_batch_start;
wire        ctrl_batch_done;
wire        ctrl_frame_done;
wire [8:0]  ctrl_global_kn;   // quad index (0-71)
wire        ctrl_busy;

ctrl_unit_fc u_ctrl_unit (
    .clk(clk), .rst_n(rst_n), .start(start),
    .mac_step(ctrl_mac_step), .batch_start(ctrl_batch_start),
    .batch_done(ctrl_batch_done), .frame_done(ctrl_frame_done),
    .global_kn(ctrl_global_kn), .busy(ctrl_busy)
);

// =========================================================================
// Input buffer (4-byte wide read, shared by both PEs)
// =========================================================================
wire [31:0] fc_input_rd_data;
wire        fc_input_rd_en = ctrl_mac_step || ctrl_batch_start;

input_buffer_fc u_input_buffer (
    .clk(clk), .rst_n(rst_n),
    .wr_en_wide(ifmap_wr_en), .wr_data_wide(ifmap_data_wide),
    .wr_pool_idx(ifmap_pool_idx),
    .rd_en(fc_input_rd_en), .rd_addr(ctrl_global_kn),
    .rd_data(fc_input_rd_data)
);

// =========================================================================
// Weight ROM (4-wide dual port: neuron 0 and neuron 1)
// =========================================================================
wire [31:0] weight_data_0, weight_data_1;
wire        weight_rd_en = fc_input_rd_en;

weight_rom_fc u_weight_rom (
    .clk(clk), .rst_n(rst_n),
    .rd_en(weight_rd_en),   .rd_addr(ctrl_global_kn),   .rd_data(weight_data_0),
    .rd_en_1(weight_rd_en), .rd_addr_1(ctrl_global_kn), .rd_data_1(weight_data_1)
);

// =========================================================================
// Bias memory
// =========================================================================
wire [15:0] bias_data_0, bias_data_1;

bias_memory_fc u_bias_memory_0 (
    .clk(clk), .rst_n(rst_n), .rd_en(1'b1), .rd_addr(1'b0), .rd_data(bias_data_0));
bias_memory_fc u_bias_memory_1 (
    .clk(clk), .rst_n(rst_n), .rd_en(1'b1), .rd_addr(1'b1), .rd_data(bias_data_1));

// =========================================================================
// Dual PE cores (4 multipliers each)
// =========================================================================
wire [7:0]  pe0_output_data, pe1_output_data;
wire        pe0_output_valid, pe1_output_valid;

fc_pe_core u_pe0 (
    .clk(clk), .rst_n(rst_n),
    .ifmap_data(fc_input_rd_data), .weight_data(weight_data_0),
    .bias_data(bias_data_0),
    .mac_step(ctrl_mac_step), .start(ctrl_batch_start),
    .quant_n(quant_n), .quant_m0(quant_m0),
    .output_data(pe0_output_data), .output_valid(pe0_output_valid),
    .output_ready(1'b1), .pe_busy(), .pe_done()
);

fc_pe_core u_pe1 (
    .clk(clk), .rst_n(rst_n),
    .ifmap_data(fc_input_rd_data), .weight_data(weight_data_1),
    .bias_data(bias_data_1),
    .mac_step(ctrl_mac_step), .start(ctrl_batch_start),
    .quant_n(quant_n), .quant_m0(quant_m0),
    .output_data(pe1_output_data), .output_valid(pe1_output_valid),
    .output_ready(1'b1), .pe_busy(), .pe_done()
);

// =========================================================================
// Output packing
// =========================================================================
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        out_data  <= 16'b0;
        out_valid <= 1'b0;
    end else begin
        out_valid <= 1'b0;
        if (pe0_output_valid && pe1_output_valid) begin
            out_data  <= {pe1_output_data, pe0_output_data};
            out_valid <= 1'b1;
        end
    end
end

assign busy = ctrl_busy;
assign frame_done = ctrl_frame_done;

endmodule

`include "ctrl_unit_fc.v"
`include "input_buffer_fc.v"
`include "weight_rom_fc.v"
`include "bias_memory_fc.v"
`include "fc_pe_core.v"
