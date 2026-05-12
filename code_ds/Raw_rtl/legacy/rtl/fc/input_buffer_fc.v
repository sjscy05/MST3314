// FC输入缓冲
// 深度288，写口来自flatten，读口由FC控制器顺序读出
module input_buffer_fc (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        wr_en,
    input  wire [8:0]  wr_addr,
    input  wire [7:0]  wr_data,
    input  wire        rd_en,
    input  wire [8:0]  rd_addr,
    output reg  [7:0]  rd_data
);
    localparam BUFFER_DEPTH = 288;
    localparam BANK_DEPTH   = 144;
    localparam BANK_COUNT   = 2;

    reg [7:0] buffer0 [0:287];
    integer i;

    initial begin
        for (i = 0; i < 288; i = i + 1) begin
            buffer0[i] = 8'b0;
        end
    end

    always @(posedge clk) begin
        if (wr_en) begin
            buffer0[wr_addr] <= wr_data;
        end
    end

    always @(*) begin
        if (rd_en) begin
            rd_data = buffer0[rd_addr];
        end else begin
            rd_data = 8'b0;
        end
    end

    // 144x8 SRAM 接入（镜像路径，保持原有功能路径不变）
    generate
    genvar b;
    for (b = 0; b < BANK_COUNT; b = b + 1) begin : FC_BUF_SRAM_BANK
        localparam integer BANK_BASE = b * BANK_DEPTH;
        wire bank_wr_hit;
        wire bank_rd_hit;
        wire [8:0] wr_addr_local;
        wire [8:0] rd_addr_local;
        wire [7:0] bank_q;

        assign bank_wr_hit = wr_en && (wr_addr >= BANK_BASE) && (wr_addr < (BANK_BASE + BANK_DEPTH));
        assign bank_rd_hit = rd_en && (rd_addr >= BANK_BASE) && (rd_addr < (BANK_BASE + BANK_DEPTH));
        assign wr_addr_local = wr_addr - BANK_BASE;
        assign rd_addr_local = rd_addr - BANK_BASE;

        S018V3EBCDSP_X36Y4D8_PR u_buf_sram (
            .Q   (bank_q),
            .CLK (clk),
            .CEN (~(bank_wr_hit || bank_rd_hit)),
            .WEN (~bank_wr_hit),
            .A   (bank_wr_hit ? wr_addr_local[7:0] : rd_addr_local[7:0]),
            .D   (wr_data)
        );
    end
    endgenerate
endmodule

