`timescale 1ns/1ps
// 单元级：验证 input_buffer_fc 在去掉占位 SRAM 后，buffer0 读写仍正确
module tb_input_buffer_fc_unit;

    localparam CLK = 10;

    reg clk;
    reg rst_n;
    reg wr_en_wide;
    reg [255:0] wr_data_wide;
    reg [3:0] wr_pool_idx;
    reg rd_en;
    reg [8:0] rd_addr;
    wire [31:0] rd_data;

    input_buffer_fc dut (
        .clk(clk),
        .rst_n(rst_n),
        .wr_en_wide(wr_en_wide),
        .wr_data_wide(wr_data_wide),
        .wr_pool_idx(wr_pool_idx),
        .rd_en(rd_en),
        .rd_addr(rd_addr),
        .rd_data(rd_data)
    );

    always #(CLK/2) clk = ~clk;

    initial begin
        clk = 0;
        rst_n = 0;
        wr_en_wide = 0;
        wr_data_wide = 256'd0;
        wr_pool_idx = 0;
        rd_en = 0;
        rd_addr = 0;
        #(CLK * 2);
        rst_n = 1;
        #(CLK * 2);

        // 在 negedge 建立写口，下一上升沿 DUT 采样（与 RTL 同步习惯一致）
        // 用 lane0 的同一字节写 pool 0..3，填满 buffer0[0..3]
        @(negedge clk);
        wr_en_wide = 1;
        wr_data_wide = {32{8'h5A}};
        wr_pool_idx = 4'd0;
        @(posedge clk);  // 写 pool 0
        @(negedge clk);
        wr_pool_idx = 4'd1;
        @(posedge clk);
        @(negedge clk);
        wr_pool_idx = 4'd2;
        @(posedge clk);
        @(negedge clk);
        wr_pool_idx = 4'd3;
        @(posedge clk);  // 写 pool 3
        @(negedge clk);
        wr_en_wide = 0;
        @(posedge clk);
        @(posedge clk);

        @(negedge clk);
        rd_en = 1;
        rd_addr = 9'd0;
        @(posedge clk);
        #0.001;
        if (rd_data !== 32'h5A5A5A5A) begin
            $display("FAIL: rd_addr=0 expect 32'h5A5A5A5A got %h", rd_data);
            $fatal(1);
        end

        @(negedge clk);
        rd_en = 0;
        @(posedge clk);

        // rd_addr=1 -> base=4，读 buffer0[7:4]，需 pool 4..7
        @(negedge clk);
        wr_en_wide = 1;
        wr_data_wide = {32{8'hA5}};
        wr_pool_idx = 4'd4;
        @(posedge clk);
        @(negedge clk);
        wr_pool_idx = 4'd5;
        @(posedge clk);
        @(negedge clk);
        wr_pool_idx = 4'd6;
        @(posedge clk);
        @(negedge clk);
        wr_pool_idx = 4'd7;
        @(posedge clk);
        @(negedge clk);
        wr_en_wide = 0;
        @(posedge clk);
        @(posedge clk);

        @(negedge clk);
        rd_en = 1;
        rd_addr = 9'd1;
        @(posedge clk);
        #0.001;
        if (rd_data !== 32'hA5A5A5A5) begin
            $display("FAIL: rd_addr=1 expect 32'hA5A5A5A5 got %h", rd_data);
            $fatal(1);
        end

        @(negedge clk);
        rd_en = 0;
        @(posedge clk);

        $display("PASS: input_buffer_fc buffer0 read/write OK after dummy SRAM removal");
        $finish(0);
    end

endmodule
