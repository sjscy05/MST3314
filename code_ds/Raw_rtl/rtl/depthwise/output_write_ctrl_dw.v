module output_write_ctrl_dw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [255:0] pe_output_data_bus,
    input  wire [31:0]  pe_output_valid_bus,
    input  wire [5:0]  output_point_idx,
    output reg  [31:0] wr_en,
    output reg  [351:0] wr_addr_bus,
    output reg  [255:0] wr_data_bus
);
    // 写回策略:
    // - 哪个通道 output_valid=1，就在该通道对应写口写入一笔
    // - 线性地址映射: channel * 36 + output_point_idx
    // - 本模块是纯组合逻辑，不引入额外延迟

    integer ch;
    reg [10:0] linear_addr;

    always @(*) begin
        // 默认关掉所有写口，只有有效通道会被置位
        wr_en = 32'b0;
        wr_addr_bus = 352'b0;
        wr_data_bus = 256'b0;

        for (ch = 0; ch < 32; ch = ch + 1) begin
            if (pe_output_valid_bus[ch]) begin
                // 地址映射：channel * 36 + 当前点位
                linear_addr = ch * 11'd36 + output_point_idx;
                wr_en[ch] = 1'b1;
                wr_addr_bus[ch*11 +: 11] = linear_addr;
                wr_data_bus[ch*8 +: 8] = pe_output_data_bus[ch*8 +: 8];
            end
        end
    end
endmodule

