module ctrl_unit_dw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire [3:0]  conv1_progress,
    output reg         mac_step,
    output reg         batch_start,
    output reg         batch_done,
    output reg         frame_done,
    output wire [3:0]  global_kn,
    output wire [4:0]  channel_idx,
    output wire [5:0]  output_point_idx,
    output reg         busy,
    output reg         ifmap_rd_en,
    output reg  [12:0] ifmap_addr,
    output reg  [5:0]  points_done
);
    // 优化后的状态机：3 个有效状态
    // WAIT_DATA → MAC_RUN → POST_WAIT → WAIT_DATA/FRAME_DONE
    // WAIT_DATA 出口合并了原 BATCH_START 的 prefetch 和 batch_start
    // POST_WAIT 出口合并了原 BATCH_DONE 的计数器推进
    localparam IDLE      = 3'b000;
    localparam WAIT_DATA = 3'b001;
    localparam MAC_RUN   = 3'b010;
    localparam POST_WAIT = 3'b011;
    localparam FRAME_DONE_S = 3'b100;

    reg [2:0] state, next_state;
    reg [3:0] tap_counter;
    reg       mac_started;
    reg [5:0] point_counter;
    reg [4:0] out_row;
    reg [1:0] out_col;
    reg [1:0] ker_row;
    reg [1:0] ker_col;
    reg [6:0] addr_calc;

    // Conv1 batch k 写 row k 和 row k+10
    wire [4:0] dw_out_row = point_counter[5:1];
    wire [4:0] dw_max_row = dw_out_row + 5'd2;
    reg  [3:0] required_batches;
    always @(*) begin
        if (dw_out_row <= 5'd7)
            required_batches = dw_out_row[3:0] + 4'd3;
        else if (dw_out_row <= 5'd9)
            required_batches = 4'd10;
        else
            required_batches = (dw_out_row - 5'd7);
    end

    wire conv1_data_ready = (conv1_progress >= required_batches);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= IDLE;
            tap_counter   <= 4'b0;
            mac_started   <= 1'b0;
            point_counter <= 6'b0;
            mac_step      <= 1'b0;
            batch_start   <= 1'b0;
            batch_done    <= 1'b0;
            frame_done    <= 1'b0;
            busy          <= 1'b0;
            ifmap_rd_en   <= 1'b0;
            ifmap_addr    <= 13'b0;
            points_done   <= 6'd0;
        end else begin
            state       <= next_state;
            mac_step    <= 1'b0;
            batch_start <= 1'b0;
            batch_done  <= 1'b0;
            frame_done  <= 1'b0;
            ifmap_rd_en <= 1'b0;

            case (state)
                IDLE: begin
                    busy          <= 1'b0;
                    tap_counter   <= 4'b0;
                    mac_started   <= 1'b0;
                    point_counter <= 6'b0;
                    if (start) points_done <= 6'd0;
                end

                WAIT_DATA: begin
                    busy <= 1'b1;
                    // 在跳转到 MAC_RUN 的同一拍完成 tap0 预取和 batch_start
                    if (next_state == MAC_RUN) begin
                        batch_start <= 1'b1;
                        ifmap_rd_en <= 1'b1;
                        tap_counter <= 4'b0;
                        mac_started <= 1'b0;
                        out_row = point_counter >> 1;
                        out_col = point_counter[0];
                        addr_calc = out_row * 4 + out_col;
                        ifmap_addr <= {6'b0, addr_calc};
                    end
                end

                MAC_RUN: begin
                    busy        <= 1'b1;
                    ifmap_rd_en <= 1'b1;
                    mac_step    <= 1'b1;

                    out_row = point_counter >> 1;
                    out_col = point_counter[0];
                    if (!mac_started) begin
                        mac_started <= 1'b1;
                        addr_calc = out_row * 4 + out_col;
                        ifmap_addr <= {6'b0, addr_calc + 7'd1};
                        tap_counter <= 4'd1;
                    end else if (tap_counter == 4'd8) begin
                        // 最后一拍 MAC，不再预取
                    end else begin
                        ker_row = (tap_counter + 1'b1) / 3;
                        ker_col = (tap_counter + 1'b1) % 3;
                        addr_calc = (out_row + ker_row) * 4 + (out_col + ker_col);
                        ifmap_addr <= {6'b0, addr_calc};
                        tap_counter <= tap_counter + 1;
                    end
                end

                POST_WAIT: begin
                    busy       <= 1'b1;
                    batch_done <= 1'b1;
                    points_done <= points_done + 1'b1;
                    if (point_counter != 6'd35)
                        point_counter <= point_counter + 1;
                end

                FRAME_DONE_S: begin
                    busy       <= 1'b0;
                    frame_done <= 1'b1;
                end
            endcase
        end
    end

    always @(*) begin
        next_state = state;
        case (state)
            IDLE:
                if (start) next_state = WAIT_DATA;

            WAIT_DATA:
                if (conv1_data_ready) next_state = MAC_RUN;

            MAC_RUN:
                if (tap_counter == 4'd8 && mac_started) next_state = POST_WAIT;

            POST_WAIT:
                if (point_counter == 6'd35) next_state = FRAME_DONE_S;
                else                        next_state = WAIT_DATA;

            FRAME_DONE_S:
                next_state = IDLE;

            default:
                next_state = IDLE;
        endcase
    end

    assign global_kn = tap_counter;
    assign channel_idx = 5'd0;
    assign output_point_idx = point_counter;
endmodule
