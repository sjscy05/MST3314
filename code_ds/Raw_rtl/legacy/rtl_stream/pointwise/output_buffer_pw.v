module output_buffer_pw (
    input  wire        clk,
    input  wire        rst_n,
    // 32-bank parallel write port
    input  wire [31:0] wr_en,
    input  wire [351:0] wr_addr_bus,   // 32 × 11 bits
    input  wire [255:0] wr_data_bus,   // 32 × 8 bits
    // Normal read port (debug)
    input  wire        rd_en,
    input  wire [10:0] rd_addr,
    output reg  [7:0]  rd_data
);
    localparam CHANNEL_COUNT = 32;
    localparam CHANNEL_DEPTH = 36;
    localparam SRAM_DEPTH    = 1152;

    // 宏输出总线：读口必须从真实 SRAM Q 引出，否则综合器会删掉行为级数组后
    // 出现 clk/控制悬空（IDS_UNCONNECTED）。不再保留与宏并行的行为级 shadow RAM。
    wire [255:0] macro_q_flat;

    generate
    genvar c;
    for (c = 0; c < CHANNEL_COUNT; c = c + 1) begin : PW_OUT_SRAM_BANK
        localparam integer CH_BASE = c * CHANNEL_DEPTH;
        wire [10:0] wr_addr_ch = wr_addr_bus[c*11 +: 11];
        wire [7:0]  wr_data_ch = wr_data_bus[c*8 +: 8];
        wire        bank_wr_hit = wr_en[c] && (wr_addr_ch >= CH_BASE) && (wr_addr_ch < (CH_BASE + CHANNEL_DEPTH));
        wire        bank_rd_hit = rd_en && (rd_addr >= CH_BASE) && (rd_addr < (CH_BASE + CHANNEL_DEPTH));
        wire [10:0] wr_addr_local = wr_addr_ch - CH_BASE;
        wire [10:0] rd_addr_local = rd_addr - CH_BASE;
        wire [7:0]  bank_q;

        S018V3EBCDSP_X36Y4D8_PR u_out_sram (
            .Q   (bank_q),
            .CLK (clk),
            .CEN (~(bank_wr_hit || bank_rd_hit)),
            .WEN (~bank_wr_hit),
            .A   (bank_wr_hit ? wr_addr_local[7:0] : rd_addr_local[7:0]),
            .D   (wr_data_ch)
        );

        assign macro_q_flat[c*8 +: 8] = bank_q;
    end
    endgenerate

    // 读口：仅调试使用；地址落在哪个 bank 就读对应宏的 Q
    wire [5:0]  rd_bank_wide = rd_addr / 11'd36;
    wire [4:0]  rd_bank_idx  = (rd_addr >= SRAM_DEPTH) ? 5'd0
                               : ((rd_bank_wide > 6'd31) ? 5'd31 : rd_bank_wide[4:0]);

    always @(*) begin
        if (!rd_en)
            rd_data = 8'b0;
        else
            rd_data = macro_q_flat[rd_bank_idx * 8 +: 8];
    end

endmodule
