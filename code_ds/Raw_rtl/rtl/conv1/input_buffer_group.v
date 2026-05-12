module input_buffer_group (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        wr_en,
    input  wire [8:0]  wr_addr,     // 写地址（工作集内0~139）
    input  wire [7:0]  wr_data,
    input  wire        rd_en,
    input  wire [8:0]  rd_addr,     // 读地址（工作集内0~139）
    output reg  [7:0]  rd_data,
    input  wire        buffer_sel
);
    // 缓冲区相关说明
    localparam INPUT_ROWS = 20;
    localparam INPUT_COLS = 7;
    localparam BUFFER_SIZE = INPUT_ROWS * INPUT_COLS; // 单缓冲有效容量 = 20x7 = 140B
    localparam SRAM_DEPTH = 144;                      // 140x8 用 144x8 宏
    
    // 缓冲区相关说明
    reg [7:0] buffer0 [0:BUFFER_SIZE-1];
    reg [7:0] buffer1 [0:BUFFER_SIZE-1];

    // SRAM 宏镜像端口
    wire [7:0] sram_q0;
    wire [7:0] sram_q1;
    wire       sram_wr_buf0;
    wire       sram_wr_buf1;

    assign sram_wr_buf0 = wr_en && (wr_addr < BUFFER_SIZE) && (buffer_sel == 1'b0);
    assign sram_wr_buf1 = wr_en && (wr_addr < BUFFER_SIZE) && (buffer_sel == 1'b1);

    // buffer0: 写入buffer_sel=0，读取用于巡检
    S018V3EBCDSP_X36Y4D8_PR u_sram_buf0 (
        .Q   (sram_q0),
        .CLK (clk),
        .CEN (1'b0),
        .WEN (~sram_wr_buf0),
        .A   (sram_wr_buf0 ? wr_addr[7:0] : rd_addr[7:0]),
        .D   (wr_data)
    );

    // buffer1: 写入buffer_sel=1，读取用于巡检
    S018V3EBCDSP_X36Y4D8_PR u_sram_buf1 (
        .Q   (sram_q1),
        .CLK (clk),
        .CEN (1'b0),
        .WEN (~sram_wr_buf1),
        .A   (sram_wr_buf1 ? wr_addr[7:0] : rd_addr[7:0]),
        .D   (wr_data)
    );

    // 缓冲区相关说明
    always @(posedge clk) begin
        if (wr_en && (wr_addr < BUFFER_SIZE)) begin
            if (buffer_sel == 1'b0) begin
                buffer0[wr_addr] <= wr_data;
            end else begin
                buffer1[wr_addr] <= wr_data;
            end
        end
    end
    
    // 读端口（组合逻辑）
    
    always @(*) begin
        if (!rst_n) begin
            rd_data = 8'b0;
        end else if (rd_en && (rd_addr < BUFFER_SIZE)) begin
            if (buffer_sel == 1'b0) begin
                rd_data = buffer1[rd_addr];
            end else begin
                rd_data = buffer0[rd_addr];
            end
        end else begin
            rd_data = 8'b0;  // 未使能或越界时输出0
        end
    end
    
    // 调试计数：统计双缓冲读写次数
    // synthesis translate_off
    integer writes_buffer0 = 0;
    integer writes_buffer1 = 0;
    integer reads_buffer0 = 0;
    integer reads_buffer1 = 0;
    
    always @(posedge clk) begin
        if (wr_en) begin
            if (buffer_sel == 1'b0) writes_buffer0 <= writes_buffer0 + 1;
            else writes_buffer1 <= writes_buffer1 + 1;
        end
        if (rd_en) begin
            if (buffer_sel == 1'b0) reads_buffer1 <= reads_buffer1 + 1;
            else reads_buffer0 <= reads_buffer0 + 1;
        end
    end
    // synthesis translate_on
    
endmodule

