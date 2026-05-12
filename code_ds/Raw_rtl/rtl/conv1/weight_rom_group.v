module weight_rom_group #(
    parameter integer BASE_ADDR = 0,
    parameter integer TOTAL_WEIGHTS = 2464
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rd_en,
    input  wire [6:0]  rd_addr,
    output reg  [7:0]  rd_data
);
    // Conv1权重ROM镜像（仿真通过 txt 十进制文件初始化）
    reg [7:0] weight_rom [0:TOTAL_WEIGHTS-1];
    integer fd;
    integer rc;
    integer idx;
    integer tmp;
    integer ch;
    
    // 从txt文件加载十进制权重
    initial begin
        for (idx = 0; idx < TOTAL_WEIGHTS; idx = idx + 1) begin
            weight_rom[idx] = 8'd0;
        end

        fd = $fopen("CNN_test_data/Param/Param_Conv_Weight.txt", "r");
        if (fd == 0) begin
            fd = $fopen("../CNN_test_data/Param/Param_Conv_Weight.txt", "r");
        end

        if (fd == 0) begin
            $display("ERROR(weight_rom_group): cannot open Param_Conv_Weight.txt");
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
            $display("INFO(weight_rom_group): loaded %0d weights from txt", idx);
        end
    end
    
    // 读端口
    always @(*) begin
        if (rd_en) begin
            rd_data = weight_rom[BASE_ADDR + rd_addr];
        end else begin
            rd_data = 8'b0;
        end
    end
    
endmodule

