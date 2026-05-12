module input_buffer_pw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        wr_en,
    input  wire [9:0]  wr_addr,
    input  wire [7:0]  wr_data,
    input  wire        rd_en,
    input  wire [9:0]  rd_addr,
    output wire [255:0] rd_data_bus,
    input  wire        buffer_sel
);
    localparam BUFFER_DEPTH = 576;
    localparam BANK_DEPTH   = 144;
    localparam BANK_COUNT   = 4;

    reg [7:0] buffer0 [0:575];
    reg [7:0] buffer1 [0:575];
    integer i;

    initial begin
        for (i = 0; i < 576; i = i + 1) begin
            buffer0[i] = 8'b0;
            buffer1[i] = 8'b0;
        end
    end

    always @(posedge clk) begin
        if (wr_en) begin
            if (wr_addr < 10'd576) begin
                if (buffer_sel == 1'b0) begin
                    buffer0[wr_addr] <= wr_data;
                end else begin
                    buffer1[wr_addr] <= wr_data;
                end
            end
        end
    end

    genvar ri;
    generate
    for (ri = 0; ri < 32; ri = ri + 1) begin : INPUT_BUFFER_RD_PACK
        assign rd_data_bus[ri*8+7:ri*8] =
            ((rd_addr + ri) < 10'd576) ?
            ((buffer_sel == 1'b0) ? buffer0[rd_addr + ri] : buffer1[rd_addr + ri]) :
            8'b0;
    end
    endgenerate

    // 144x8 SRAM 接入（镜像路径，保持原有并行读行为）
    generate
    genvar b;
    for (b = 0; b < BANK_COUNT; b = b + 1) begin : PW_BUF0_SRAM_BANK
        localparam integer BANK_BASE = b * BANK_DEPTH;
        wire bank_wr_hit;
        wire bank_rd_hit;
        wire [9:0] wr_addr_local;
        wire [9:0] rd_addr_local;
        wire [7:0] bank_q;

        assign bank_wr_hit = wr_en && (buffer_sel == 1'b0) && (wr_addr >= BANK_BASE) && (wr_addr < (BANK_BASE + BANK_DEPTH));
        assign bank_rd_hit = rd_en && (buffer_sel == 1'b0) && (rd_addr >= BANK_BASE) && (rd_addr < (BANK_BASE + BANK_DEPTH));
        assign wr_addr_local = wr_addr - BANK_BASE;
        assign rd_addr_local = rd_addr - BANK_BASE;

        S018V3EBCDSP_X36Y4D8_PR u_buf0_sram (
            .Q   (bank_q),
            .CLK (clk),
            .CEN (~(bank_wr_hit || bank_rd_hit)),
            .WEN (~bank_wr_hit),
            .A   (bank_wr_hit ? wr_addr_local[7:0] : rd_addr_local[7:0]),
            .D   (wr_data)
        );
    end
    endgenerate

    generate
    genvar c;
    for (c = 0; c < BANK_COUNT; c = c + 1) begin : PW_BUF1_SRAM_BANK
        localparam integer BANK_BASE = c * BANK_DEPTH;
        wire bank_wr_hit;
        wire bank_rd_hit;
        wire [9:0] wr_addr_local;
        wire [9:0] rd_addr_local;
        wire [7:0] bank_q;

        assign bank_wr_hit = wr_en && (buffer_sel == 1'b1) && (wr_addr >= BANK_BASE) && (wr_addr < (BANK_BASE + BANK_DEPTH));
        assign bank_rd_hit = rd_en && (buffer_sel == 1'b1) && (rd_addr >= BANK_BASE) && (rd_addr < (BANK_BASE + BANK_DEPTH));
        assign wr_addr_local = wr_addr - BANK_BASE;
        assign rd_addr_local = rd_addr - BANK_BASE;

        S018V3EBCDSP_X36Y4D8_PR u_buf1_sram (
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

