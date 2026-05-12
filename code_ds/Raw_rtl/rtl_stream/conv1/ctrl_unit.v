// Conv1 控制器 — 双批并行版
// 5个超级批次(每个处理2个原始batch), 77 MAC/超级批次
module ctrl_unit (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    output reg         mac_step,
    output reg         batch_start,
    output reg         frame_done,
    output reg  [6:0]  global_kn,
    output reg  [6:0]  batch_count,     // super-batch index (0-4)
    output reg         busy
);
    localparam IDLE        = 2'b00;
    localparam BATCH_START = 2'b01;
    localparam MAC_RUN     = 2'b10;
    localparam BATCH_DONE  = 2'b11;

    localparam MAC_PER_POINT   = 77;
    localparam NUM_SUPER_BATCH = 5;
    localparam MAC_CYCLES      = MAC_PER_POINT;

    reg [1:0] state, next_state;
    reg [6:0] batch_counter;
    reg [6:0] mac_cycle_counter;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            batch_counter <= 7'b0;
            mac_cycle_counter <= 7'b0;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            frame_done <= 1'b0;
            global_kn <= 7'b0;
            batch_count <= 7'b0;
            busy <= 1'b0;
        end else begin
            state <= next_state;
            mac_step <= 1'b0;
            batch_start <= 1'b0;
            frame_done <= 1'b0;

            case (state)
                IDLE: begin
                    busy <= 1'b0;
                    batch_counter <= 7'b0;
                    mac_cycle_counter <= 7'b0;
                    global_kn <= 7'b0;
                    batch_count <= 7'b0;
                end

                BATCH_START: begin
                    busy <= 1'b1;
                    batch_start <= 1'b1;
                    batch_count <= batch_counter;
                    mac_cycle_counter <= 7'b0;
                    global_kn <= 7'b0;
                end

                MAC_RUN: begin
                    busy <= 1'b1;
                    if (mac_cycle_counter < MAC_CYCLES) begin
                        mac_step <= 1'b1;
                        mac_cycle_counter <= mac_cycle_counter + 1;
                        global_kn <= mac_cycle_counter;
                    end
                end

                BATCH_DONE: begin
                    busy <= 1'b1;
                    if (batch_counter == NUM_SUPER_BATCH - 1)
                        frame_done <= 1'b1;
                    batch_counter <= batch_counter + 1;
                end
            endcase
        end
    end

    always @(*) begin
        next_state = state;
        case (state)
            IDLE:        if (start) next_state = BATCH_START;
            BATCH_START: next_state = MAC_RUN;
            MAC_RUN:     if (mac_cycle_counter == MAC_CYCLES) next_state = BATCH_DONE;
            BATCH_DONE:  if (batch_counter < NUM_SUPER_BATCH - 1) next_state = BATCH_START;
                         else next_state = IDLE;
            default:     next_state = IDLE;
        endcase
    end

endmodule
