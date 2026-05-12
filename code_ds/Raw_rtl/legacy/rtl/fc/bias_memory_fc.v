// FC偏置存储
// bias_mem[0]/bias_mem[1]分别对应两个输出神经元
module bias_memory_fc (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rd_en,
    input  wire        rd_addr,
    output reg  [15:0] rd_data
);
    reg [15:0] bias_mem [0:1];
    integer fd;
    integer rc;
    integer idx;
    integer tmp;
    integer ch;

    initial begin
        for (idx = 0; idx < 2; idx = idx + 1) begin
            bias_mem[idx] = 16'd0;
        end

        fd = $fopen("CNN_test_data/Param/Param_Linear_Bias.txt", "r");
        if (fd == 0) begin
            fd = $fopen("../CNN_test_data/Param/Param_Linear_Bias.txt", "r");
        end

        if (fd == 0) begin
            $display("ERROR(bias_memory_fc): cannot open Param_Linear_Bias.txt");
        end else begin
            idx = 0;
            while ((!$feof(fd)) && (idx < 2)) begin
                rc = $fscanf(fd, "%d", tmp);
                if (rc == 1) begin
                    bias_mem[idx] = tmp[15:0];
                    idx = idx + 1;
                end else begin
                    ch = $fgetc(fd);
                end
            end
            $fclose(fd);
            $display("INFO(bias_memory_fc): loaded %0d bias values from txt", idx);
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

