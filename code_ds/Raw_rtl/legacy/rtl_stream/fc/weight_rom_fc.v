// FC权重ROM — 4宽读取版

// 每端口每周期读出4个权重 (32 bits)

// 地址布局：0..287为输出0权重，288..575为输出1权重

module weight_rom_fc (

    input  wire        clk,

    input  wire        rst_n,

    input  wire        rd_en,

    input  wire [8:0]  rd_addr,       // quad index for neuron 0 (0-71)

    output wire [31:0] rd_data,       // 4 weights: {w3, w2, w1, w0}

    input  wire        rd_en_1,

    input  wire [8:0]  rd_addr_1,     // quad index for neuron 1 (0-71)

    output wire [31:0] rd_data_1      // 4 weights: {w3, w2, w1, w0}

);

    reg [7:0] weight_rom [0:575];



    initial begin

        $readmemh("weights_fc.hex", weight_rom);

    end



    wire [9:0] base0 = {rd_addr[6:0], 2'b00};         // rd_addr * 4

    wire [9:0] base1 = {rd_addr_1[6:0], 2'b00} + 10'd288;  // rd_addr_1 * 4 + 288



    assign rd_data   = rd_en   ? {weight_rom[base0+3], weight_rom[base0+2],

                                  weight_rom[base0+1], weight_rom[base0]}   : 32'b0;

    assign rd_data_1 = rd_en_1 ? {weight_rom[base1+3], weight_rom[base1+2],

                                  weight_rom[base1+1], weight_rom[base1]}   : 32'b0;

endmodule

