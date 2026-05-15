module output_buffer_dw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [31:0] wr_en,
    input  wire [351:0] wr_addr_bus,
    input  wire [255:0] wr_data_bus,
    input  wire        rd_en,
    input  wire [10:0] rd_addr,
    output reg  [7:0]  rd_data,
    input  wire        wide_rd_en,
    input  wire [5:0]  wide_rd_point,
    output wire [255:0] wide_rd_data
);
    localparam CHANNEL_COUNT = 32;
    localparam CHANNEL_DEPTH = 36;

    // 32 通道输出共用一块线性 SRAM，地址范围 0~1151
    // 地址约定:
    // - 写地址由 output_write_ctrl_dw 生成(channel*36 + point)
    // - 读地址由 testbench/后续层直接给线性地址
    reg [7:0] sram_mem [0:1151];
    integer i;
    integer ch;
    reg [10:0] wr_addr_i;
    reg [7:0]  wr_data_i;

    initial begin
        for (i = 0; i < 1152; i = i + 1) begin
            sram_mem[i] = 8'b0;
        end
    end

    always @(posedge clk) begin
        // 每个通道独立写入自己的线性地址
        for (ch = 0; ch < 32; ch = ch + 1) begin
            wr_addr_i = wr_addr_bus[ch*11 +: 11];
            wr_data_i = wr_data_bus[ch*8 +: 8];
            if (wr_en[ch] && (wr_addr_i < 11'd1152)) begin
                sram_mem[wr_addr_i] <= wr_data_i;
            end
        end
    end

    always @(*) begin
        if (rd_en) begin
            rd_data = sram_mem[rd_addr];
        end else begin
            rd_data = 8'b0;
        end
    end

    genvar wch;
    generate
    for (wch = 0; wch < 32; wch = wch + 1) begin : WIDE_RD_GEN
        wire [7:0] raw_val;
        assign raw_val = sram_mem[wch * 36 + wide_rd_point];
        assign wide_rd_data[wch*8 +: 8] = (wide_rd_en && ({5'b0, wide_rd_point} + wch * 36) < 1152)
            ? (raw_val[7] ? 8'b0 : raw_val) : 8'b0;
    end
    endgenerate

    // 144x8 SRAM 接入（按通道分bank镜像）
    generate
    genvar c;
    for (c = 0; c < CHANNEL_COUNT; c = c + 1) begin : DW_OUT_SRAM_BANK
        localparam integer CH_BASE = c * CHANNEL_DEPTH;
        wire [10:0] wr_addr_ch;
        wire [7:0]  wr_data_ch;
        wire        bank_wr_hit;
        wire        bank_rd_hit;
        wire [10:0] wr_addr_local;
        wire [10:0] rd_addr_local;
        wire [7:0]  bank_q;

        assign wr_addr_ch = wr_addr_bus[c*11 +: 11];
        assign wr_data_ch = wr_data_bus[c*8 +: 8];
        assign bank_wr_hit = wr_en[c] && (wr_addr_ch >= CH_BASE) && (wr_addr_ch < (CH_BASE + CHANNEL_DEPTH));
        assign bank_rd_hit = rd_en && (rd_addr >= CH_BASE) && (rd_addr < (CH_BASE + CHANNEL_DEPTH));
        assign wr_addr_local = wr_addr_ch - CH_BASE;
        assign rd_addr_local = rd_addr - CH_BASE;

        S018V3EBCDSP_X36Y4D8_PR u_out_sram (
            .Q   (bank_q),
            .CLK (clk),
            .CEN (~(bank_wr_hit || bank_rd_hit)),
            .WEN (~bank_wr_hit),
            .A   (bank_wr_hit ? wr_addr_local[7:0] : rd_addr_local[7:0]),
            .D   (wr_data_ch)
        );
    end
    endgenerate
endmodule

