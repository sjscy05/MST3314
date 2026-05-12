// FC权重ROM
// 地址布局：0..287为输出0权重，288..575为输出1权重
module weight_rom_fc (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rd_en,
    input  wire [9:0]  rd_addr,
    output reg  [7:0]  rd_data
);
    reg [7:0] weight_rom [0:575];
    integer fd;
    integer rc;
    integer idx;
    integer tmp;
    integer ch;

    initial begin
        for (idx = 0; idx < 576; idx = idx + 1) begin
            weight_rom[idx] = 8'd0;
        end

        fd = $fopen("CNN_test_data/Param/Param_Linear_Weight.txt", "r");
        if (fd == 0) begin
            fd = $fopen("../CNN_test_data/Param/Param_Linear_Weight.txt", "r");
        end

        if (fd == 0) begin
            $display("ERROR(weight_rom_fc): cannot open Param_Linear_Weight.txt");
        end else begin
            idx = 0;
            while ((!$feof(fd)) && (idx < 576)) begin
                rc = $fscanf(fd, "%d", tmp);
                if (rc == 1) begin
                    weight_rom[idx] = tmp[7:0];
                    idx = idx + 1;
                end else begin
                    ch = $fgetc(fd);
                end
            end
            $fclose(fd);
            $display("INFO(weight_rom_fc): loaded %0d weights from txt", idx);
        end
    end

    always @(*) begin
        if (rd_en) begin
            rd_data = weight_rom[rd_addr];
        end else begin
            rd_data = 8'b0;
        end
    end

endmodule

