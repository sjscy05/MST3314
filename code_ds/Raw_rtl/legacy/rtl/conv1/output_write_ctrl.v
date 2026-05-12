module output_write_ctrl (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [2047:0] pe_output_data_bus,
    input  wire [255:0]  pe_output_valid_bus,
    input  wire [6:0]  batch_count,
    output reg  [31:0] wr_en,
    output reg  [415:0] wr_addr_bus,
    output reg  [255:0] wr_data_bus,
    output wire        busy
);
    reg        active;
    reg        capture_pending;
    reg [6:0]  batch_count_latched;
    reg [3:0]  lane_idx;
    reg [2047:0] pe_data_latched;
    reg [6:0]  point_idx;
    reg [4:0]  channel_idx;
    reg [1:0]  col_idx;
    reg [6:0]  row_base;
    reg [6:0]  local_point;
    integer ch;
    integer pe_idx;

    assign busy = active || capture_pending;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active <= 1'b0;
            capture_pending <= 1'b0;
            batch_count_latched <= 7'b0;
            lane_idx <= 4'b0;
            pe_data_latched <= 2048'b0;
            wr_en <= 32'b0;
            wr_addr_bus <= 416'b0;
            wr_data_bus <= 256'b0;
        end else begin
            wr_en <= 32'b0;

            // 仅在本批 256 路输出全部有效时抓取一次，避免抓到半拍数据
            if (!active && !capture_pending && (&pe_output_valid_bus)) begin
                capture_pending <= 1'b1;
                batch_count_latched <= batch_count;
                pe_data_latched <= pe_output_data_bus;
                lane_idx <= 4'd0;
            end else if (capture_pending) begin
                active <= 1'b1;
                capture_pending <= 1'b0;
            end

            if (active) begin
                if (lane_idx < 4'd8) begin
                    col_idx = lane_idx[1:0];
                    row_base = lane_idx[2] ? 7'd40 : 7'd0;
                    local_point = (batch_count_latched << 2) + col_idx;
                    point_idx = row_base + local_point;
                    for (ch = 0; ch < 32; ch = ch + 1) begin
                        pe_idx = (ch << 3) + lane_idx;
                        channel_idx = ch[4:0];
                        wr_en[ch] <= 1'b1;
                        wr_addr_bus[ch*13 +: 13] <= (channel_idx * 13'd80) + point_idx;
                        wr_data_bus[ch*8 +: 8] <= pe_data_latched[pe_idx*8 +: 8];
                    end
                    lane_idx <= lane_idx + 1'b1;
                end else begin
                    active <= 1'b0;
                end
            end
        end
    end
endmodule

