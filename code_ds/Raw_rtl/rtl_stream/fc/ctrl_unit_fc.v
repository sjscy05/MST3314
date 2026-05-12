// FC控制器 — 4-MAC版
// 72个MAC周期 (每周期4个乘法), 两个PE同时计算两个神经元
module ctrl_unit_fc (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    output reg         mac_step,
    output reg         batch_start,
    output reg         batch_done,
    output reg         frame_done,
    output wire [8:0]  global_kn,    // quad index (0-71)
    output reg         busy
);
    localparam IDLE        = 3'b000;
    localparam BATCH_START = 3'b001;
    localparam MAC_RUN     = 3'b010;
    localparam BATCH_DONE  = 3'b011;
    localparam FRAME_DONE_S = 3'b100;

    localparam MAC_QUADS = 72;  // 288 / 4

    reg [2:0] state, next_state;
    reg [8:0] kn_counter;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            kn_counter <= 9'b0;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            batch_done <= 1'b0;
            frame_done <= 1'b0;
            busy <= 1'b0;
        end else begin
            state <= next_state;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            batch_done <= 1'b0;
            frame_done <= 1'b0;

            case (state)
                IDLE: begin
                    busy <= 1'b0;
                    kn_counter <= 9'b0;
                end
                BATCH_START: begin
                    busy <= 1'b1;
                    batch_start <= 1'b1;
                end
                MAC_RUN: begin
                    busy <= 1'b1;
                    mac_step <= 1'b1;
                    if (kn_counter == MAC_QUADS - 1)
                        kn_counter <= 9'b0;
                    else
                        kn_counter <= kn_counter + 1;
                end
                BATCH_DONE: begin
                    busy <= 1'b1;
                    batch_done <= 1'b1;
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
            IDLE:         if (start) next_state = BATCH_START;
            BATCH_START:  next_state = MAC_RUN;
            MAC_RUN:      if (kn_counter == MAC_QUADS - 1) next_state = BATCH_DONE;
            BATCH_DONE:   next_state = FRAME_DONE_S;
            FRAME_DONE_S: next_state = IDLE;
            default:      next_state = IDLE;
        endcase
    end

    assign global_kn = kn_counter;
endmodule
