module weight_rom_dw #(
    parameter integer BASE_ADDR = 0,
    parameter integer TOTAL_WEIGHTS = 288
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rd_en,
    input  wire [3:0]  rd_addr,
    output reg [7:0]   rd_data
);
    // 权重组织方式:
    // - 文件 Param_DWConv_Weight.txt 存放 32 通道 * 9 tap = 288 个权重
    // - 每个 ROM 通过 BASE_ADDR 选取本通道的 9 个权重窗口
    // - rd_addr 由 global_kn 提供(0~8)
    reg [7:0] weight_rom [0:TOTAL_WEIGHTS-1];
    integer fd;
    integer rc;
    integer idx;
    integer tmp;
    integer ch;

    initial begin
        for (idx = 0; idx < TOTAL_WEIGHTS; idx = idx + 1) begin
            weight_rom[idx] = 8'd0;
        end

        fd = $fopen("CNN_test_data/Param/Param_DWConv_Weight.txt", "r");
        if (fd == 0) begin
            fd = $fopen("../CNN_test_data/Param/Param_DWConv_Weight.txt", "r");
        end

        if (fd == 0) begin
            $display("ERROR(weight_rom_dw): cannot open Param_DWConv_Weight.txt");
        end else begin
            idx = 0;
            while ((!$feof(fd)) && (idx < TOTAL_WEIGHTS)) begin
                rc = $fscanf(fd, "%d", tmp);
                if (rc == 1) begin
                    weight_rom[idx] = tmp[7:0];
                    idx = idx + 1;
                end else begin
                    ch = $fgetc(fd);
                end
            end
            $fclose(fd);
            $display("INFO(weight_rom_dw): loaded %0d weights from txt", idx);
        end
    end

    always @(*) begin
        if (rd_en) begin
            rd_data = weight_rom[BASE_ADDR + rd_addr];
        end else begin
            rd_data = 8'b0;
        end
    end

endmodule

