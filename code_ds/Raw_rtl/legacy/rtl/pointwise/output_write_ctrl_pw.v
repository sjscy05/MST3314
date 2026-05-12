module output_write_ctrl_pw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        batch_start,
    input  wire [511:0] pe_output_data_bus,
    input  wire [63:0]  pe_output_valid_bus,
    input  wire [5:0]  channel_idx,
    input  wire [5:0]  output_point_idx,
    output reg         wr_en,
    output reg  [10:0] wr_addr,
    output reg  [7:0]  wr_data,
    output reg         batch_written
);
    reg        pending_write;
    reg [5:0]  pending_channel;
    reg [5:0]  pending_point;
    reg [5:0]  selected_lane;
    reg [10:0] linear_addr;
    reg        can_write_now;

    always @(*) begin
        selected_lane = pending_point[0] ? (pending_channel + 6'd32) : pending_channel;
        linear_addr = pending_channel * 11'd36 + pending_point;
        can_write_now = pending_write && pe_output_valid_bus[selected_lane];
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pending_write <= 1'b0;
            pending_channel <= 6'b0;
            pending_point <= 6'b0;
            wr_en <= 1'b0;
            wr_addr <= 11'b0;
            wr_data <= 8'b0;
            batch_written <= 1'b0;
        end else begin
            wr_en <= 1'b0;
            batch_written <= 1'b0;

            if (can_write_now) begin
                wr_en <= 1'b1;
                wr_addr <= linear_addr;
                wr_data <= pe_output_data_bus >> (selected_lane*8);
                batch_written <= 1'b1;
                pending_write <= 1'b0;
            end

            if (batch_start) begin
                pending_write <= 1'b1;
                pending_channel <= channel_idx;
                pending_point <= output_point_idx;
            end
        end
    end
endmodule

