// 输出写回控制 — 双批并行版
// 依次写回PE阵列A和B的输出，每批8 lane = 16 cycles total
module output_write_ctrl (
    input  wire        clk,
    input  wire        rst_n,
    // PE阵列A (batch 2k)
    input  wire [2047:0] pe_output_data_bus_a,
    input  wire [255:0]  pe_output_valid_bus_a,
    // PE阵列B (batch 2k+1)
    input  wire [2047:0] pe_output_data_bus_b,
    input  wire [255:0]  pe_output_valid_bus_b,
    input  wire [6:0]  batch_count,           // super-batch index (0-4)
    output reg  [31:0] wr_en,
    output reg  [415:0] wr_addr_bus,
    output reg  [255:0] wr_data_bus,
    output wire        busy
);
    reg        active;
    reg        capture_pending;
    reg [6:0]  batch_count_latched;
    reg [4:0]  lane_idx;           // 0-15: 0-7 for batch A, 8-15 for batch B
    reg [2047:0] pe_data_a_latched;
    reg [2047:0] pe_data_b_latched;
    integer ch;
    integer pe_idx;
    reg [6:0]  actual_batch;
    reg [3:0]  actual_lane;

    assign busy = active || capture_pending;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active <= 1'b0;
            capture_pending <= 1'b0;
            batch_count_latched <= 7'b0;
            lane_idx <= 5'b0;
            pe_data_a_latched <= 2048'b0;
            pe_data_b_latched <= 2048'b0;
            wr_en <= 32'b0;
            wr_addr_bus <= 416'b0;
            wr_data_bus <= 256'b0;
        end else begin
            wr_en <= 32'b0;

            if (!active && !capture_pending && (&pe_output_valid_bus_a) && (&pe_output_valid_bus_b)) begin
                capture_pending <= 1'b1;
                batch_count_latched <= batch_count;
                pe_data_a_latched <= pe_output_data_bus_a;
                pe_data_b_latched <= pe_output_data_bus_b;
                lane_idx <= 5'd0;
            end else if (capture_pending) begin
                active <= 1'b1;
                capture_pending <= 1'b0;
            end

            if (active) begin
                if (lane_idx < 5'd16) begin
                    // lane 0-7: batch A (2*super), lane 8-15: batch B (2*super+1)
                    actual_batch = (lane_idx < 5'd8) ?
                        (batch_count_latched * 7'd2) :
                        (batch_count_latched * 7'd2 + 7'd1);
                    actual_lane = (lane_idx < 5'd8) ? lane_idx[3:0] : (lane_idx[3:0] - 4'd8);

                    for (ch = 0; ch < 32; ch = ch + 1) begin
                        pe_idx = (ch << 3) + actual_lane;
                        wr_en[ch] <= 1'b1;

                        if (actual_lane < 4'd4)
                            wr_addr_bus[ch*13 +: 13] <= (ch[4:0] * 13'd80)
                                + (actual_batch * 13'd4 + {9'b0, actual_lane[1:0]});
                        else
                            wr_addr_bus[ch*13 +: 13] <= (ch[4:0] * 13'd80)
                                + ((actual_batch + 13'd10) * 13'd4 + {9'b0, actual_lane[1:0]});

                        if (lane_idx < 5'd8)
                            wr_data_bus[ch*8 +: 8] <= pe_data_a_latched[pe_idx*8 +: 8];
                        else
                            wr_data_bus[ch*8 +: 8] <= pe_data_b_latched[pe_idx*8 +: 8];
                    end
                    lane_idx <= lane_idx + 1'b1;
                end else begin
                    active <= 1'b0;
                end
            end
        end
    end
endmodule
