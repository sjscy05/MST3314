// Pointwise控制器
// 负责：加载输入缓冲、驱动32拍MAC、等待写回、推进(channel/point/group)坐标
module ctrl_unit_pw (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire        batch_written,
    input  wire        pe_all_idle,
    output reg         mac_step,
    output reg         batch_start,
    output reg         batch_done,
    output reg         frame_done,
    output wire [4:0]  global_kn,
    output wire [5:0]  channel_idx,
    output wire [5:0]  output_point_idx,
    output reg         busy,
    output reg         ifmap_rd_en,
    output reg  [10:0] ifmap_addr,
    output wire [9:0]  load_index,
    output wire        load_phase
);
    localparam IDLE        = 3'b000;
    localparam LOAD_INPUT  = 3'b001;
    localparam BATCH_START = 3'b010;
    localparam MAC_RUN     = 3'b011;
    localparam WAIT_WRITE  = 3'b100;
    localparam ADVANCE     = 3'b101;
    localparam FRAME_DONE  = 3'b110;

    reg [2:0] state, next_state;
    reg [4:0] kn_counter;
    reg [5:0] channel_counter;
    reg [4:0] point_counter;
    reg [10:0] batch_counter;
    reg [9:0] load_counter;
    reg [1:0] group_counter; // 0/1，对应每个点的两组输入
    reg       load_prime_done;
    reg [4:0] load_channel_idx;
    reg [4:0] load_point_local;
    reg [5:0] load_point_abs;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            kn_counter <= 5'b0;
            channel_counter <= 6'b0;
            point_counter <= 5'b0;
            batch_counter <= 11'b0;
            load_counter <= 10'b0;
            group_counter <= 2'b0;
            load_prime_done <= 1'b0;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            batch_done <= 1'b0;
            frame_done <= 1'b0;
            busy <= 1'b0;
            ifmap_rd_en <= 1'b0;
            ifmap_addr <= 11'b0;
        end else begin
            state <= next_state;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            batch_done <= 1'b0;
            frame_done <= 1'b0;
            ifmap_rd_en <= 1'b0;

            case (state)
                IDLE: begin
                    busy <= 1'b0;
                    kn_counter <= 5'b0;
                    channel_counter <= 6'b0;
                    point_counter <= 5'b0;
                    batch_counter <= 11'b0;
                    load_counter <= 10'b0;
                    group_counter <= 2'b0;
                    load_prime_done <= 1'b0;
                end

                LOAD_INPUT: begin
                    busy <= 1'b1;
                    ifmap_rd_en <= 1'b1;
                    load_channel_idx = load_counter[4:0];
                    load_point_local = load_counter[9:5];
                    load_point_abs = {load_point_local, 1'b0} + group_counter[0];
                    ifmap_addr <= (load_channel_idx * 11'd36) + load_point_abs;

                    // 每次进入LOAD_INPUT先prime一拍，保证首个通道(k=0)不丢失。
                    if (!load_prime_done) begin
                        load_prime_done <= 1'b1;
                    end else if (next_state == BATCH_START) begin
                        load_counter <= 10'b0;
                        load_prime_done <= 1'b0;
                    end else begin
                        load_counter <= load_counter + 1;
                    end
                end

                BATCH_START: begin
                    busy <= 1'b1;
                    if (pe_all_idle) begin
                        batch_start <= 1'b1;
                        kn_counter <= 5'b0;
                    end
                end

                MAC_RUN: begin
                    busy <= 1'b1;
                    mac_step <= 1'b1;
                    if (kn_counter == 5'd31) begin
                        kn_counter <= 5'b0;
                    end else begin
                        kn_counter <= kn_counter + 1;
                    end
                end

                WAIT_WRITE: begin
                    busy <= 1'b1;
                end

                ADVANCE: begin
                    busy <= 1'b1;
                    batch_done <= 1'b1;
                    if (next_state == LOAD_INPUT) begin
                        load_prime_done <= 1'b0;
                    end
                    if (batch_counter != 11'd1151) begin
                        batch_counter <= batch_counter + 1'b1;
                    end
                    // channel优先递增，满32后切group；group满2后point+1
                    if (channel_counter == 6'd31) begin
                        channel_counter <= 6'b0;
                        if (group_counter == 2'd1) begin
                            group_counter <= 2'b0;
                            if (point_counter == 5'd17) begin
                                point_counter <= 5'b0;
                            end else begin
                                point_counter <= point_counter + 1'b1;
                            end
                        end else begin
                            group_counter <= 2'b1;
                        end
                    end else begin
                        channel_counter <= channel_counter + 1'b1;
                    end
                end

                FRAME_DONE: begin
                    busy <= 1'b0;
                    frame_done <= 1'b1;
                end
            endcase
        end
    end

    always @(*) begin
        next_state = state;
        case (state)
            IDLE: begin
                if (start) begin
                    next_state = LOAD_INPUT;
                end
            end

            LOAD_INPUT: begin
                if (load_counter == 10'd575) begin
                    next_state = BATCH_START;
                end
            end

            BATCH_START: begin
                if (pe_all_idle) begin
                    next_state = MAC_RUN;
                end
            end

            MAC_RUN: begin
                if (kn_counter == 5'd31) begin
                    next_state = WAIT_WRITE;
                end
            end

            WAIT_WRITE: begin
                if (batch_written) begin
                    next_state = ADVANCE;
                end
            end

            ADVANCE: begin
                if (batch_counter == 11'd1151) begin
                    next_state = FRAME_DONE;
                end else if (channel_counter == 6'd31) begin
                    next_state = LOAD_INPUT;
                end else begin
                    next_state = BATCH_START;
                end
            end

            FRAME_DONE: begin
                next_state = IDLE;
            end

            default: begin
                next_state = IDLE;
            end
        endcase
    end

    assign global_kn = kn_counter;
    assign channel_idx = channel_counter;
    assign output_point_idx = {point_counter, 1'b0} + group_counter[0];
    assign load_index = load_counter;
    assign load_phase = group_counter[0];
endmodule

