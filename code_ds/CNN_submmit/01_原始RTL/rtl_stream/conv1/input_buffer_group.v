// 双读口输入缓冲 — 支持两个PE阵列同时读取不同地址
module input_buffer_group (
    input  wire        clk,
    input  wire        rst_n,
    // Wide write port (4 bytes per cycle)
    input  wire        wr_en,
    input  wire [8:0]  wr_base_addr,
    input  wire [31:0] wr_data_wide,
    // Read port A (batch 2k)
    input  wire        rd_en,
    input  wire [8:0]  rd_addr,
    output reg  [7:0]  rd_data,
    // Read port B (batch 2k+1)
    input  wire        rd_en_b,
    input  wire [8:0]  rd_addr_b,
    output reg  [7:0]  rd_data_b,
    input  wire        buffer_sel
);
    localparam INPUT_ROWS  = 20;
    localparam INPUT_COLS  = 7;
    localparam BUFFER_SIZE = INPUT_ROWS * INPUT_COLS;  // 140

    reg [7:0] buffer0 [0:BUFFER_SIZE-1];
    reg [7:0] buffer1 [0:BUFFER_SIZE-1];

    wire [8:0] addr_p1 = wr_base_addr + 9'd1;
    wire [8:0] addr_p2 = wr_base_addr + 9'd2;
    wire [8:0] addr_p3 = wr_base_addr + 9'd3;

    S018V3EBCDSP_X36Y4D8_PR u_sram_buf0 (
        .Q(), .CLK(clk), .CEN(1'b1), .WEN(1'b1), .A(8'b0), .D(8'b0));
    S018V3EBCDSP_X36Y4D8_PR u_sram_buf1 (
        .Q(), .CLK(clk), .CEN(1'b1), .WEN(1'b1), .A(8'b0), .D(8'b0));

    always @(posedge clk) begin
        if (wr_en) begin
            if (buffer_sel == 1'b0) begin
                if (wr_base_addr < BUFFER_SIZE) buffer0[wr_base_addr] <= wr_data_wide[7:0];
                if (addr_p1 < BUFFER_SIZE)      buffer0[addr_p1]      <= wr_data_wide[15:8];
                if (addr_p2 < BUFFER_SIZE)      buffer0[addr_p2]      <= wr_data_wide[23:16];
                if (addr_p3 < BUFFER_SIZE)      buffer0[addr_p3]      <= wr_data_wide[31:24];
            end else begin
                if (wr_base_addr < BUFFER_SIZE) buffer1[wr_base_addr] <= wr_data_wide[7:0];
                if (addr_p1 < BUFFER_SIZE)      buffer1[addr_p1]      <= wr_data_wide[15:8];
                if (addr_p2 < BUFFER_SIZE)      buffer1[addr_p2]      <= wr_data_wide[23:16];
                if (addr_p3 < BUFFER_SIZE)      buffer1[addr_p3]      <= wr_data_wide[31:24];
            end
        end
    end

    // Read port A
    always @(*) begin
        if (!rst_n)
            rd_data = 8'b0;
        else if (rd_en && (rd_addr < BUFFER_SIZE))
            rd_data = (buffer_sel == 1'b0) ? buffer1[rd_addr] : buffer0[rd_addr];
        else
            rd_data = 8'b0;
    end

    // Read port B
    always @(*) begin
        if (!rst_n)
            rd_data_b = 8'b0;
        else if (rd_en_b && (rd_addr_b < BUFFER_SIZE))
            rd_data_b = (buffer_sel == 1'b0) ? buffer1[rd_addr_b] : buffer0[rd_addr_b];
        else
            rd_data_b = 8'b0;
    end

endmodule
