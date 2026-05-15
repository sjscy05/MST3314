// PW权重ROM — 双端口版 (每周期读出2个权重)

// rd_addr = pair_index (0-15)

// rd_data_0 = weight[2*pair_index], rd_data_1 = weight[2*pair_index+1]

module weight_rom_pw #(

    parameter integer BASE_ADDR = 0,

    parameter integer TOTAL_WEIGHTS = 1024

) (

    input  wire        clk,

    input  wire        rst_n,

    input  wire        rd_en,

    input  wire [4:0]  rd_addr,     // pair index (0-15)

    output reg  [7:0]  rd_data_0,   // even-channel weight

    output reg  [7:0]  rd_data_1    // odd-channel weight

);

    reg [7:0] weight_rom [0:TOTAL_WEIGHTS-1];



    initial begin

        $readmemh("weights_pointwise.hex", weight_rom);

    end



    always @(*) begin

        if (rd_en) begin

            rd_data_0 = weight_rom[BASE_ADDR + {rd_addr, 1'b0}];

            rd_data_1 = weight_rom[BASE_ADDR + {rd_addr, 1'b0} + 1];

        end else begin

            rd_data_0 = 8'b0;

            rd_data_1 = 8'b0;

        end

    end

endmodule

