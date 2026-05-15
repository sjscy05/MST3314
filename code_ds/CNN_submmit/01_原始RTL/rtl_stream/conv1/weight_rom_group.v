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
    // Conv1权重：与 code_ds/weights_conv1.hex 一致
    reg [7:0] weight_rom [0:TOTAL_WEIGHTS-1];

    initial begin
        $readmemh("weights_conv1.hex", weight_rom);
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
