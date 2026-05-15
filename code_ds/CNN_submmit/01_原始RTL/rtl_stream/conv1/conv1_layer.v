// Conv1层 — 双批并行版 (512 PEs)
// 每个超级批次同时处理 batch 2k 和 batch 2k+1
module conv1_layer (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire [255:0] ifmap_data_bus,
    input  wire [7:0]   ifmap_wr_en_bus,
    input  wire [8:0]   ifmap_base_addr,
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,
    input  wire        out_rd_en,
    input  wire [12:0] out_rd_addr,
    output wire [255:0]  out_rd_data,
    output wire        busy,
    output wire        frame_done,
    output wire [3:0]  conv1_progress
);

localparam OUTPUT_WIDTH     = 4;
localparam KERNEL_HEIGHT    = 11;
localparam KERNEL_WIDTH     = 7;
localparam CHANNELS         = 32;
localparam DATA_GROUP       = 8;
localparam TOTAL_PES        = CHANNELS * DATA_GROUP; // 256

// =========================================================================
// 控制单元
// =========================================================================
wire        ctrl_mac_step;
wire        ctrl_batch_start;
wire        ctrl_frame_done;
wire [6:0]  ctrl_global_kn;
wire [6:0]  ctrl_batch_count;  // super-batch 0-4
wire        ctrl_busy;

ctrl_unit u_ctrl_unit (
    .clk(clk), .rst_n(rst_n), .start(start),
    .mac_step(ctrl_mac_step), .batch_start(ctrl_batch_start),
    .frame_done(ctrl_frame_done), .global_kn(ctrl_global_kn),
    .batch_count(ctrl_batch_count), .busy(ctrl_busy)
);

// =========================================================================
// 输入缓冲 — 双读口
// =========================================================================
wire [7:0]  ifmap_rd_data_a [0:DATA_GROUP-1];
wire [7:0]  ifmap_rd_data_b [0:DATA_GROUP-1];
wire [DATA_GROUP*8-1:0] ifmap_rd_data_bus_a;
wire [DATA_GROUP*8-1:0] ifmap_rd_data_bus_b;
wire [8:0]  ifmap_rd_addr_a [0:DATA_GROUP-1];
wire [8:0]  ifmap_rd_addr_b [0:DATA_GROUP-1];
wire        ifmap_rd_en;

reg         ifmap_buffer_sel;
reg         ifmap_frame_wr_done_d;
wire        ifmap_frame_wr_done;

generate
genvar g;
for (g = 0; g < DATA_GROUP; g = g + 1) begin : INPUT_BUFFER_GROUP_INST
    input_buffer_group u_input_buffer (
        .clk(clk), .rst_n(rst_n),
        .wr_en(ifmap_wr_en_bus[g]),
        .wr_base_addr(ifmap_base_addr),
        .wr_data_wide(ifmap_data_bus[g*32 +: 32]),
        .rd_en(ifmap_rd_en), .rd_addr(ifmap_rd_addr_a[g]),
        .rd_data(ifmap_rd_data_a[g]),
        .rd_en_b(ifmap_rd_en), .rd_addr_b(ifmap_rd_addr_b[g]),
        .rd_data_b(ifmap_rd_data_b[g]),
        .buffer_sel(ifmap_buffer_sel)
    );
end
endgenerate

generate
genvar pa;
for (pa = 0; pa < DATA_GROUP; pa = pa + 1) begin : PACK_A
    assign ifmap_rd_data_bus_a[pa*8+7:pa*8] = ifmap_rd_data_a[pa];
    assign ifmap_rd_data_bus_b[pa*8+7:pa*8] = ifmap_rd_data_b[pa];
end
endgenerate

// =========================================================================
// 权重 ROM（共享，两组PE阵列使用相同权重）
// =========================================================================
wire [7:0]  weight_rd_data [0:CHANNELS-1];
wire [CHANNELS*8-1:0] weight_rd_data_bus;
wire [6:0]  weight_rd_addr [0:CHANNELS-1];
wire        weight_rd_en;

generate
genvar w;
for (w = 0; w < CHANNELS; w = w + 1) begin : WEIGHT_ROM_GROUP_INST
    weight_rom_group #(.BASE_ADDR(w * 77)) u_weight_rom (
        .clk(clk), .rst_n(rst_n),
        .rd_en(weight_rd_en), .rd_addr(weight_rd_addr[w]),
        .rd_data(weight_rd_data[w])
    );
end
endgenerate

generate
genvar wi;
for (wi = 0; wi < CHANNELS; wi = wi + 1) begin : WEIGHT_PACK
    assign weight_rd_data_bus[wi*8+7:wi*8] = weight_rd_data[wi];
end
endgenerate

// =========================================================================
// 偏置存储
// =========================================================================
wire [511:0] bias_rd_data_bus;

generate
genvar b;
for (b = 0; b < CHANNELS; b = b + 1) begin : BIAS_PACK
    wire [15:0] bias_value;
    bias_memory u_bias_memory (
        .clk(clk), .rst_n(rst_n),
        .rd_en(1'b1), .rd_addr(b[4:0]), .rd_data(bias_value)
    );
    assign bias_rd_data_bus[b*16+15:b*16] = bias_value;
end
endgenerate

// =========================================================================
// 双PE阵列 — 256 PEs each
// =========================================================================
wire [TOTAL_PES*8-1:0] pe_output_data_bus_a, pe_output_data_bus_b;
wire [TOTAL_PES-1:0]   pe_output_valid_bus_a, pe_output_valid_bus_b;
wire [TOTAL_PES-1:0]   pe_busy_bus_a, pe_busy_bus_b;
wire [TOTAL_PES-1:0]   pe_done_bus_a, pe_done_bus_b;

pe_array u_pe_array_a (
    .clk(clk), .rst_n(rst_n),
    .ifmap_data_bus(ifmap_rd_data_bus_a),
    .weight_data_bus(weight_rd_data_bus),
    .bias_data_bus(bias_rd_data_bus),
    .batch_start(ctrl_batch_start),
    .quant_n(quant_n), .quant_m0(quant_m0),
    .output_data_bus(pe_output_data_bus_a),
    .output_valid_bus(pe_output_valid_bus_a),
    .pe_busy_bus(pe_busy_bus_a),
    .pe_done_bus(pe_done_bus_a)
);

pe_array u_pe_array_b (
    .clk(clk), .rst_n(rst_n),
    .ifmap_data_bus(ifmap_rd_data_bus_b),
    .weight_data_bus(weight_rd_data_bus),
    .bias_data_bus(bias_rd_data_bus),
    .batch_start(ctrl_batch_start),
    .quant_n(quant_n), .quant_m0(quant_m0),
    .output_data_bus(pe_output_data_bus_b),
    .output_valid_bus(pe_output_valid_bus_b),
    .pe_busy_bus(pe_busy_bus_b),
    .pe_done_bus(pe_done_bus_b)
);

// =========================================================================
// 输出缓冲
// =========================================================================
wire [31:0]  out_wr_en;
wire [415:0] out_wr_addr_bus;
wire [255:0] out_wr_data_bus;
wire [31:0]  out_rd_en_bus;
wire [415:0] out_rd_addr_bus;
wire [255:0] out_rd_data_bus;
wire         out_write_busy;

output_buffer u_output_buffer (
    .clk(clk), .rst_n(rst_n),
    .wr_en(out_wr_en), .wr_addr_bus(out_wr_addr_bus), .wr_data_bus(out_wr_data_bus),
    .rd_en(out_rd_en_bus), .rd_addr_bus(out_rd_addr_bus), .rd_data_bus(out_rd_data_bus)
);

reg [6:0] batch_count_for_write;

output_write_ctrl u_output_write_ctrl (
    .clk(clk), .rst_n(rst_n),
    .pe_output_data_bus_a(pe_output_data_bus_a),
    .pe_output_valid_bus_a(pe_output_valid_bus_a),
    .pe_output_data_bus_b(pe_output_data_bus_b),
    .pe_output_valid_bus_b(pe_output_valid_bus_b),
    .batch_count(batch_count_for_write),
    .wr_en(out_wr_en), .wr_addr_bus(out_wr_addr_bus), .wr_data_bus(out_wr_data_bus),
    .busy(out_write_busy)
);

// =========================================================================
// 地址与控制
// =========================================================================
wire [3:0] kernel_row = ctrl_global_kn / 7;
wire [2:0] kernel_col = ctrl_global_kn % 7;

assign ifmap_rd_en  = ctrl_mac_step;
assign weight_rd_en = ctrl_mac_step;

generate
genvar ag;
for (ag = 0; ag < DATA_GROUP; ag = ag + 1) begin : IFMAP_ADDR_GEN
    // PE阵列A: batch 2*super_batch
    assign ifmap_rd_addr_a[ag] = (ctrl_batch_count * 9'd2 + kernel_row) * 9'd7 + kernel_col;
    // PE阵列B: batch 2*super_batch + 1
    assign ifmap_rd_addr_b[ag] = (ctrl_batch_count * 9'd2 + 9'd1 + kernel_row) * 9'd7 + kernel_col;
end
endgenerate

generate
genvar rg;
for (rg = 0; rg < CHANNELS; rg = rg + 1) begin : READ_ADDR_GEN
    assign weight_rd_addr[rg] = ctrl_global_kn;
    assign out_rd_en_bus[rg]  = out_rd_en;
    assign out_rd_addr_bus[rg*13 +: 13] = (rg * 13'd80) + out_rd_addr;
end
endgenerate

assign out_rd_data = out_rd_data_bus;

// =========================================================================
// 双缓冲与帧完成
// =========================================================================
assign ifmap_frame_wr_done = (|ifmap_wr_en_bus) && (ifmap_base_addr == 9'd136);

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        ifmap_buffer_sel <= 1'b0;
        ifmap_frame_wr_done_d <= 1'b0;
        batch_count_for_write <= 7'b0;
    end else begin
        ifmap_frame_wr_done_d <= ifmap_frame_wr_done;
        if (ifmap_frame_wr_done && !ifmap_frame_wr_done_d)
            ifmap_buffer_sel <= ~ifmap_buffer_sel;
        if (ctrl_batch_start)
            batch_count_for_write <= ctrl_batch_count;
    end
end

reg frame_done_hold;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        frame_done_hold <= 1'b0;
    else if (ctrl_frame_done)
        frame_done_hold <= 1'b1;
    else if (frame_done_hold && !out_write_busy)
        frame_done_hold <= 1'b0;
end

assign busy       = ctrl_busy || frame_done_hold || out_write_busy;
assign frame_done = frame_done_hold && !out_write_busy;

// =========================================================================
// 层间流水进度：每完成一个超级批次 = 2个原始批次
// =========================================================================
reg        out_write_busy_prev;
reg [3:0]  batches_written;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        out_write_busy_prev <= 1'b0;
        batches_written <= 4'd0;
    end else begin
        out_write_busy_prev <= out_write_busy;
        if (start)
            batches_written <= 4'd0;
        else if (out_write_busy_prev && !out_write_busy)
            batches_written <= batches_written + 4'd2;
    end
end

assign conv1_progress = batches_written;

endmodule

`include "ctrl_unit.v"
`include "input_buffer_group.v"
`include "weight_rom_group.v"
`include "bias_memory.v"
`include "pe_array.v"
`include "output_buffer.v"
`include "output_write_ctrl.v"
`include "pe_core.v"
