module output_buffer (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [31:0] wr_en,
    input  wire [415:0] wr_addr_bus,
    input  wire [255:0] wr_data_bus,
    input  wire [31:0] rd_en,
    input  wire [415:0] rd_addr_bus,
    output reg  [255:0] rd_data_bus
);
    // 输出缓存：逻辑上为32个通道bank，每通道80个点，共2560字节
    localparam SRAM_DEPTH = 2560;
    localparam CHANNEL_COUNT = 32;
    localparam CHANNEL_DEPTH = 80;

    reg [7:0] sram_mem [0:SRAM_DEPTH-1];
    integer i;
    integer w;
    reg [12:0] wr_addr_i;
    reg [7:0]  wr_data_i;
    reg [12:0] rd_addr_i;

    initial begin
        for (i = 0; i < SRAM_DEPTH; i = i + 1) begin
            sram_mem[i] = 8'b0;
        end
    end

    // 写端口
    always @(posedge clk) begin
        for (w = 0; w < 32; w = w + 1) begin
            wr_addr_i = wr_addr_bus[w*13 +: 13];
            wr_data_i = wr_data_bus[w*8 +: 8];
            if (wr_en[w] && (wr_addr_i < SRAM_DEPTH)) begin
                sram_mem[wr_addr_i] <= wr_data_i;
            end
        end
    end

    // 读端口（组合逻辑）
    always @(*) begin
        rd_data_bus = 256'b0;
        if (rst_n) begin
            for (w = 0; w < 32; w = w + 1) begin
                rd_addr_i = rd_addr_bus[w*13 +: 13];
                if (rd_en[w] && (rd_addr_i < SRAM_DEPTH)) begin
                    rd_data_bus[w*8 +: 8] = sram_mem[rd_addr_i];
                end
            end
        end
    end

    // 144x8 SRAM 接入（按通道分bank镜像）
    generate
    genvar c;
    for (c = 0; c < CHANNEL_COUNT; c = c + 1) begin : CONV1_OUT_SRAM_BANK
        localparam integer CH_BASE = c * CHANNEL_DEPTH;
        wire [12:0] wr_addr_ch;
        wire [12:0] rd_addr_ch;
        wire [7:0]  wr_data_ch;
        wire        bank_wr_hit;
        wire        bank_rd_hit;
        wire [12:0] wr_addr_local;
        wire [12:0] rd_addr_local;
        wire [7:0]  bank_q;

        assign wr_addr_ch = wr_addr_bus[c*13 +: 13];
        assign rd_addr_ch = rd_addr_bus[c*13 +: 13];
        assign wr_data_ch = wr_data_bus[c*8 +: 8];
        assign bank_wr_hit = wr_en[c] && (wr_addr_ch >= CH_BASE) && (wr_addr_ch < (CH_BASE + CHANNEL_DEPTH));
        assign bank_rd_hit = rd_en[c] && (rd_addr_ch >= CH_BASE) && (rd_addr_ch < (CH_BASE + CHANNEL_DEPTH));
        assign wr_addr_local = wr_addr_ch - CH_BASE;
        assign rd_addr_local = rd_addr_ch - CH_BASE;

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

