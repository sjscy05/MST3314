// 32-bank parallel output write controller for 64-PE pointwise layer
// Captures 512 bits of PE output, writes 32 channels per cycle (2 cycles per batch),
// and generates wide stream output for pooling.
//
// 写端口按通道拆成 generate 内独立 always，避免单块深层循环+优先级赋值触发
// 综合器 MUX-chain 优化崩溃（如 ZenSyn optimizeModule）。
module output_write_ctrl_pw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [511:0] pe_output_data_bus,
    input  wire [63:0]  pe_output_valid_bus,
    input  wire [5:0]  output_point_even,
    input  wire [5:0]  output_point_odd,
    // 32-bank parallel write port
    output reg  [31:0] wr_en,
    output reg  [351:0] wr_addr_bus,
    output reg  [255:0] wr_data_bus,
    // Wide stream to pooling
    output reg  [255:0] stream_data,
    output reg         stream_valid,
    output reg  [5:0]  stream_point,
    // Handshake
    output wire        can_accept,
    output wire        all_done
);
    reg [511:0] data_latched;
    reg [5:0]   pt_even_latched;
    reg [5:0]   pt_odd_latched;
    reg         has_data;
    reg         write_phase;   // 0 = even, 1 = odd

    wire pe_valid_pulse = |pe_output_valid_bus[31:0];

    assign can_accept = !has_data;
    assign all_done   = !has_data;

    integer sc;

    // 捕获与宽流输出；bank 写控制在下方 generate 中按通道拆分
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            has_data     <= 1'b0;
            write_phase  <= 1'b0;
            stream_data  <= 256'b0;
            stream_valid <= 1'b0;
            stream_point <= 6'b0;
            data_latched <= 512'b0;
            pt_even_latched <= 6'b0;
            pt_odd_latched  <= 6'b0;
        end else begin
            stream_valid <= 1'b0;

            // Capture PE output（has_data 下一拍生效，故写端口仍在下一周期启动）
            if (pe_valid_pulse && !has_data) begin
                data_latched    <= pe_output_data_bus;
                pt_even_latched <= output_point_even;
                pt_odd_latched  <= output_point_odd;
                has_data        <= 1'b1;
                write_phase     <= 1'b0;
            end

            if (has_data) begin
                if (write_phase == 1'b0) begin
                    stream_valid <= 1'b1;
                    stream_point <= pt_even_latched;
                    for (sc = 0; sc < 32; sc = sc + 1)
                        stream_data[sc*8 +: 8] <= data_latched[sc*8 +: 8];
                    write_phase <= 1'b1;
                end else begin
                    stream_valid <= 1'b1;
                    stream_point <= pt_odd_latched;
                    for (sc = 0; sc < 32; sc = sc + 1)
                        stream_data[sc*8 +: 8] <= data_latched[(32+sc)*8 +: 8];
                    has_data <= 1'b0;
                end
            end
        end
    end

    genvar gi;
    generate
        for (gi = 0; gi < 32; gi = gi + 1) begin : GW_CH
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    wr_en[gi] <= 1'b0;
                    wr_addr_bus[gi*11 +: 11] <= 11'b0;
                    wr_data_bus[gi*8 +: 8] <= 8'b0;
                end else begin
                    wr_en[gi] <= 1'b0;
                    if (has_data) begin
                        if (write_phase == 1'b0) begin
                            wr_en[gi] <= 1'b1;
                            wr_addr_bus[gi*11 +: 11] <= gi * 11'd36 + {5'b0, pt_even_latched};
                            wr_data_bus[gi*8 +: 8] <= data_latched[gi*8 +: 8];
                        end else begin
                            wr_en[gi] <= 1'b1;
                            wr_addr_bus[gi*11 +: 11] <= gi * 11'd36 + {5'b0, pt_odd_latched};
                            wr_data_bus[gi*8 +: 8] <= data_latched[(32+gi)*8 +: 8];
                        end
                    end
                end
            end
        end
    endgenerate
endmodule
