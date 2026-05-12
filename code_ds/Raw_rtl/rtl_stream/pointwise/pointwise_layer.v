// =============================================================================
// Pointwise (1×1 Conv) Layer — 64-PE dual-group, dual-MAC, 32-bank output
// Group 0 (PEs 0-31): even spatial point
// Group 1 (PEs 32-63): odd spatial point
// 18 batches × 16 MAC = 288 MAC cycles (dual-MAC: 2 channels/cycle)
// =============================================================================

module pointwise_layer (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,

    output wire        dw_wide_rd_en,
    output wire [5:0]  dw_wide_rd_point,
    input  wire [255:0] dw_wide_rd_data,

    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,

    output wire [255:0] out_stream_data_wide,
    output wire        out_stream_valid,
    output wire [5:0]  out_stream_point,

    input  wire [5:0]  dw_progress,

    output wire        busy,
    output wire        frame_done
);

localparam OUTPUT_CHANNELS = 32;
localparam WEIGHT_ROM_DEPTH = 32;

// =========================================================================
// Control signals
// =========================================================================
wire        ctrl_mac_step;
wire        ctrl_batch_start;
wire        ctrl_batch_done;
wire        ctrl_frame_done;
wire [4:0]  ctrl_global_kn;      // pair index 0-15
wire [5:0]  ctrl_channel_idx;
wire [5:0]  ctrl_output_point_even;
wire [5:0]  ctrl_output_point_odd;
wire        ctrl_busy;
wire        ctrl_dw_wide_rd_en;
wire [5:0]  ctrl_dw_wide_rd_point;
wire        ctrl_latch_group0;
wire        ctrl_latch_group1;
wire        owc_can_accept;
wire        owc_all_done;

wire [511:0] pe_output_data_bus;
wire [63:0]  pe_output_valid_bus;
wire [63:0]  pe_busy_bus;
wire [63:0]  pe_done_bus;
wire         pe_all_idle;

wire [OUTPUT_CHANNELS*8-1:0] weight_rd_data_bus_0;  // even weights
wire [OUTPUT_CHANNELS*8-1:0] weight_rd_data_bus_1;  // odd weights
wire [511:0] pw_bias_all;
wire [15:0]  pw_bias_rd_data;
wire         pw_weight_rd_en;

wire [31:0]  pw_out_wr_en;
wire [351:0] pw_out_wr_addr_bus;
wire [255:0] pw_out_wr_data_bus;

// =========================================================================
// Input data latching
// =========================================================================
reg [255:0] group0_ifmap;
reg [255:0] group1_ifmap;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        group0_ifmap <= 256'b0;
        group1_ifmap <= 256'b0;
    end else begin
        if (ctrl_latch_group0) group0_ifmap <= dw_wide_rd_data;
        if (ctrl_latch_group1) group1_ifmap <= dw_wide_rd_data;
    end
end

assign dw_wide_rd_en = ctrl_dw_wide_rd_en;
assign dw_wide_rd_point = ctrl_dw_wide_rd_point;

// =========================================================================
// Submodules
// =========================================================================

ctrl_unit_pw u_ctrl_unit (
    .clk(clk), .rst_n(rst_n), .start(start),
    .can_accept(owc_can_accept), .all_writes_done(owc_all_done),
    .pe_all_idle(pe_all_idle), .dw_progress(dw_progress),
    .mac_step(ctrl_mac_step), .batch_start(ctrl_batch_start),
    .batch_done(ctrl_batch_done), .frame_done(ctrl_frame_done),
    .global_kn(ctrl_global_kn), .channel_idx(ctrl_channel_idx),
    .output_point_even(ctrl_output_point_even),
    .output_point_odd(ctrl_output_point_odd),
    .busy(ctrl_busy),
    .dw_wide_rd_en(ctrl_dw_wide_rd_en),
    .dw_wide_rd_point(ctrl_dw_wide_rd_point),
    .latch_group0(ctrl_latch_group0),
    .latch_group1(ctrl_latch_group1)
);

generate
genvar ch;
for (ch = 0; ch < OUTPUT_CHANNELS; ch = ch + 1) begin : WEIGHT_ROM_CHANNEL_INST
    weight_rom_pw #(
        .BASE_ADDR(ch * WEIGHT_ROM_DEPTH)
    ) u_weight_rom (
        .clk(clk), .rst_n(rst_n),
        .rd_en(pw_weight_rd_en),
        .rd_addr(ctrl_global_kn),
        .rd_data_0(weight_rd_data_bus_0[ch*8+7:ch*8]),
        .rd_data_1(weight_rd_data_bus_1[ch*8+7:ch*8])
    );
end
endgenerate

bias_memory_pw u_bias_memory (
    .clk(clk), .rst_n(rst_n),
    .rd_en(1'b1), .rd_addr(ctrl_channel_idx[4:0]),
    .rd_data(pw_bias_rd_data), .rd_data_all(pw_bias_all)
);

pe_array_pw u_pe_array (
    .clk(clk), .rst_n(rst_n),
    .group0_ifmap_data(group0_ifmap),
    .group1_ifmap_data(group1_ifmap),
    .weight_data_bus_0(weight_rd_data_bus_0),
    .weight_data_bus_1(weight_rd_data_bus_1),
    .bias_data_all(pw_bias_all),
    .mac_step(ctrl_mac_step), .batch_start(ctrl_batch_start),
    .quant_n(quant_n), .quant_m0(quant_m0),
    .output_data_bus(pe_output_data_bus),
    .output_valid_bus(pe_output_valid_bus),
    .pe_busy_bus(pe_busy_bus),
    .pe_done_bus(pe_done_bus)
);

output_write_ctrl_pw u_output_write_ctrl (
    .clk(clk), .rst_n(rst_n),
    .pe_output_data_bus(pe_output_data_bus),
    .pe_output_valid_bus(pe_output_valid_bus),
    .output_point_even(ctrl_output_point_even),
    .output_point_odd(ctrl_output_point_odd),
    .wr_en(pw_out_wr_en), .wr_addr_bus(pw_out_wr_addr_bus),
    .wr_data_bus(pw_out_wr_data_bus),
    .stream_data(out_stream_data_wide),
    .stream_valid(out_stream_valid),
    .stream_point(out_stream_point),
    .can_accept(owc_can_accept), .all_done(owc_all_done)
);

// =========================================================================
// Signal connections
// =========================================================================
assign pw_weight_rd_en = ctrl_mac_step || ctrl_batch_start;
assign pe_all_idle = ~(|pe_busy_bus);

assign busy = ctrl_busy;
assign frame_done = ctrl_frame_done;

endmodule

`include "ctrl_unit_pw.v"
`include "weight_rom_pw.v"
`include "bias_memory_pw.v"
`include "pe_array_pw.v"
`include "output_write_ctrl_pw.v"
`include "pointwise_pe_core.v"
