// FC input buffer — 4字节宽读口版
// Write: 32 channels in parallel per cycle (from flatten)
// Read:  4 consecutive bytes per cycle (for 4-MAC PE)
module input_buffer_fc (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        wr_en_wide,
    input  wire [255:0] wr_data_wide,
    input  wire [3:0]  wr_pool_idx,
    input  wire        rd_en,
    input  wire [8:0]  rd_addr,       // quad index (0-71)
    output wire [31:0] rd_data        // 4 bytes: {d3, d2, d1, d0}
);
    localparam BUFFER_DEPTH = 288;

    reg [7:0] buffer0 [0:287];
    integer i;

    initial begin
        for (i = 0; i < BUFFER_DEPTH; i = i + 1)
            buffer0[i] = 8'b0;
    end

    always @(posedge clk) begin
        if (wr_en_wide) begin
            for (i = 0; i < 32; i = i + 1)
                buffer0[i * 9 + wr_pool_idx] <= wr_data_wide[i*8 +: 8];
        end
    end

    wire [8:0] base = {rd_addr[6:0], 2'b00};  // rd_addr * 4
    assign rd_data = rd_en ? {buffer0[base + 3], buffer0[base + 2],
                              buffer0[base + 1], buffer0[base]} : 32'b0;

    generate
    genvar b;
    for (b = 0; b < 2; b = b + 1) begin : FC_BUF_SRAM_BANK
        wire [7:0] bank_q;
        S018V3EBCDSP_X36Y4D8_PR u_buf_sram (
            .Q(bank_q), .CLK(clk), .CEN(1'b1), .WEN(1'b1), .A(8'b0), .D(8'b0));
    end
    endgenerate
endmodule
