module weight_rom_dw #(
    parameter integer BASE_ADDR = 0,
    parameter integer TOTAL_WEIGHTS = 288
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rd_en,
    input  wire [3:0]  rd_addr,
    output reg [7:0]   rd_data
);
    // 权重组织方式:
    // - 文件 Param_DWConv_Weight.txt 存放 32 通道 * 9 tap = 288 个权重
    // - 每个 ROM 通过 BASE_ADDR 选取本通道的 9 个权重窗口
    // - rd_addr 由 global_kn 提供(0~8)
    reg [7:0] weight_rom [0:TOTAL_WEIGHTS-1];

    initial begin
        $readmemh("weights_depthwise.hex", weight_rom);
    end

    always @(*) begin
        if (rd_en) begin
            rd_data = weight_rom[BASE_ADDR + rd_addr];
        end else begin
            rd_data = 8'b0;
        end
    end

endmodule
