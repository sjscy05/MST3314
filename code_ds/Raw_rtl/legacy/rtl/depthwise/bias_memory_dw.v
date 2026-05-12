module bias_memory_dw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rd_en,
    input  wire [4:0]  rd_addr,
    output reg  [15:0] rd_data
);
    // 偏置组织方式:
    // - 文件 Param_DWConv_Bias.txt 存放 32 个通道偏置
    // - rd_addr 直接使用通道号(0~31)
    reg [15:0] bias_mem [0:31];
    integer fd;
    integer rc;
    integer idx;
    integer tmp;
    integer ch;

    initial begin
        for (idx = 0; idx < 32; idx = idx + 1) begin
            bias_mem[idx] = 16'd0;
        end

        fd = $fopen("CNN_test_data/Param/Param_DWConv_Bias.txt", "r");
        if (fd == 0) begin
            fd = $fopen("../CNN_test_data/Param/Param_DWConv_Bias.txt", "r");
        end

        if (fd == 0) begin
            $display("ERROR(bias_memory_dw): cannot open Param_DWConv_Bias.txt");
        end else begin
            idx = 0;
            while ((!$feof(fd)) && (idx < 32)) begin
                rc = $fscanf(fd, "%d", tmp);
                if (rc == 1) begin
                    bias_mem[idx] = tmp[15:0];
                    idx = idx + 1;
                end else begin
                    ch = $fgetc(fd);
                end
            end
            $fclose(fd);
            $display("INFO(bias_memory_dw): loaded %0d bias values from txt", idx);
        end
    end

    always @(*) begin
        if (rd_en) begin
            rd_data = bias_mem[rd_addr];
        end else begin
            rd_data = 16'b0;
        end
    end
endmodule

