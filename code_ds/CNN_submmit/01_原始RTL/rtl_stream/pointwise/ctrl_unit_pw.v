// PW控制器 — 64PE双组版
// 18批次，每批处理2个空间点(偶/奇)，32次MAC
// dw_progress 检查防止超前读取未完成的DW数据
module ctrl_unit_pw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire        can_accept,      // output_write_ctrl has free bank
    input  wire        all_writes_done, // output_write_ctrl fully idle
    input  wire        pe_all_idle,
    input  wire [5:0]  dw_progress,     // DW completed points count (0-36)
    output reg         mac_step,
    output reg         batch_start,
    output reg         batch_done,
    output reg         frame_done,
    output wire [4:0]  global_kn,
    output wire [5:0]  channel_idx,
    output wire [5:0]  output_point_even,
    output wire [5:0]  output_point_odd,
    output reg         busy,
    output reg         dw_wide_rd_en,
    output reg  [5:0]  dw_wide_rd_point,
    output reg         latch_group0,
    output reg         latch_group1
);
    localparam IDLE        = 3'd0;
    localparam READ_0      = 3'd1;
    localparam READ_1      = 3'd2;
    localparam MAC_RUN     = 3'd3;
    localparam WAIT_PE     = 3'd4;
    localparam ADVANCE     = 3'd5;
    localparam WAIT_WRITE  = 3'd6;
    localparam FRAME_DONE_S = 3'd7;

    localparam TOTAL_BATCHES = 18;

    reg [2:0] state, next_state;
    reg [4:0] kn_counter;
    reg [4:0] weight_addr_d;
    reg [4:0] point_counter;
    reg [1:0] wait_cnt;

    // Next batch (point_counter+1) reads DW points 2*(pc+1) and 2*(pc+1)+1
    // Requires dw_progress >= 2*(pc+1) + 2 = 2*pc + 4
    wire [5:0] dw_required = {point_counter, 1'b0} + 6'd4;
    wire       dw_data_ready = (dw_progress >= dw_required);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            kn_counter <= 5'b0;
            weight_addr_d <= 5'b0;
            point_counter <= 5'b0;
            wait_cnt <= 2'b0;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            batch_done <= 1'b0;
            frame_done <= 1'b0;
            busy <= 1'b0;
            dw_wide_rd_en <= 1'b0;
            dw_wide_rd_point <= 6'b0;
            latch_group0 <= 1'b0;
            latch_group1 <= 1'b0;
        end else begin
            state <= next_state;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            batch_done <= 1'b0;
            frame_done <= 1'b0;
            dw_wide_rd_en <= 1'b0;
            latch_group0 <= 1'b0;
            latch_group1 <= 1'b0;
            weight_addr_d <= kn_counter;

            case (state)
                IDLE: begin
                    busy <= 1'b0;
                    kn_counter <= 5'b0;
                    point_counter <= 5'b0;
                    wait_cnt <= 2'b0;
                end

                READ_0: begin
                    busy <= 1'b1;
                    dw_wide_rd_en <= 1'b1;
                    dw_wide_rd_point <= {point_counter, 1'b0};
                    latch_group0 <= 1'b1;
                    kn_counter <= 5'b0;
                end

                READ_1: begin
                    dw_wide_rd_en <= 1'b1;
                    dw_wide_rd_point <= {point_counter, 1'b1};
                    latch_group1 <= 1'b1;
                    batch_start <= 1'b1;
                end

                MAC_RUN: begin
                    mac_step <= 1'b1;
                    kn_counter <= kn_counter + 1'b1;
                end

                WAIT_PE: begin
                    wait_cnt <= wait_cnt + 1'b1;
                end

                ADVANCE: begin
                    batch_done <= (wait_cnt != 2'd0) ? 1'b1 : 1'b0;
                    wait_cnt <= 2'b0;
                    if (next_state == READ_0)
                        point_counter <= point_counter + 1'b1;
                end

                WAIT_WRITE: begin
                end

                FRAME_DONE_S: begin
                    busy <= 1'b0;
                    frame_done <= 1'b1;
                end
            endcase
        end
    end

    always @(*) begin
        next_state = state;
        case (state)
            IDLE:        if (start) next_state = READ_0;
            READ_0:      next_state = READ_1;
            READ_1:      next_state = MAC_RUN;
            MAC_RUN:     if (kn_counter == 5'd15) next_state = WAIT_PE;
            WAIT_PE:     if (wait_cnt == 2'd1) next_state = ADVANCE;
            ADVANCE: begin
                if (wait_cnt == 2'd0) begin
                    if (point_counter == TOTAL_BATCHES - 1)
                        next_state = WAIT_WRITE;
                    else if (can_accept && dw_data_ready)
                        next_state = READ_0;
                end
            end
            WAIT_WRITE:  if (all_writes_done) next_state = FRAME_DONE_S;
            FRAME_DONE_S: next_state = IDLE;
            default:     next_state = IDLE;
        endcase
    end

    assign global_kn = weight_addr_d;
    assign channel_idx = 6'b0;
    assign output_point_even = {point_counter, 1'b0};
    assign output_point_odd  = {point_counter, 1'b1};
endmodule
