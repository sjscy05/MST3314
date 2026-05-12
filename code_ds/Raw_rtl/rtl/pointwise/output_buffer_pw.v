module output_buffer_pw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        wr_en,
    input  wire [10:0] wr_addr,
    input  wire [7:0]  wr_data,
    input  wire        rd_en,
    input  wire [10:0] rd_addr,
    output reg  [7:0]  rd_data
);
    localparam BUFFER_DEPTH = 1152;
    localparam BANK_DEPTH   = 144;
    localparam BANK_COUNT   = 8;

    wire [63:0] macro_q_flat;

    generate
    genvar b;
    for (b = 0; b < BANK_COUNT; b = b + 1) begin : PW_OUT_SRAM_BANK
        localparam integer BANK_BASE = b * BANK_DEPTH;
        wire bank_wr_hit;
        wire bank_rd_hit;
        wire [10:0] wr_addr_local;
        wire [10:0] rd_addr_local;
        wire [7:0] bank_q;

        assign bank_wr_hit = wr_en && (wr_addr >= BANK_BASE) && (wr_addr < (BANK_BASE + BANK_DEPTH));
        assign bank_rd_hit = rd_en && (rd_addr >= BANK_BASE) && (rd_addr < (BANK_BASE + BANK_DEPTH));
        assign wr_addr_local = wr_addr - BANK_BASE;
        assign rd_addr_local = rd_addr - BANK_BASE;

        S018V3EBCDSP_X36Y4D8_PR u_out_sram (
            .Q   (bank_q),
            .CLK (clk),
            .CEN (~(bank_wr_hit || bank_rd_hit)),
            .WEN (~bank_wr_hit),
            .A   (bank_wr_hit ? wr_addr_local[7:0] : rd_addr_local[7:0]),
            .D   (wr_data)
        );

        assign macro_q_flat[b*8 +: 8] = bank_q;
    end
    endgenerate

    wire [3:0] rd_bank_wide = rd_addr / 11'd144;
    wire [2:0] rd_bank_idx  = (rd_addr >= BUFFER_DEPTH) ? 3'd0
                               : ((rd_bank_wide > 4'd7) ? 3'd7 : rd_bank_wide[2:0]);

    always @(*) begin
        if (!rd_en)
            rd_data = 8'b0;
        else
            rd_data = macro_q_flat[rd_bank_idx * 8 +: 8];
    end
endmodule
