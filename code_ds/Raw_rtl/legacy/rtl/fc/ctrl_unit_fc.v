// FC控制器
// 时序：IDLE -> BATCH_START -> MAC_RUN(288拍) -> BATCH_DONE，重复两次后FRAME_DONE
module ctrl_unit_fc (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    output reg         mac_step,
    output reg         batch_start,
    output reg         batch_done,
    output reg         frame_done,
    output wire [8:0]  global_kn,
    output wire        output_idx,
    output reg         busy
);
    localparam IDLE        = 3'b000;
    localparam BATCH_START = 3'b001;
    localparam MAC_RUN     = 3'b010;
    localparam BATCH_DONE  = 3'b011;
    localparam FRAME_DONE  = 3'b100;

    reg [2:0] state, next_state;
    reg [8:0] kn_counter;
    reg       output_counter; // 0/1，对应两个输出神经元

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            kn_counter <= 9'b0;
            output_counter <= 1'b0;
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
                    output_counter <= 1'b0;
                end

                BATCH_START: begin
                    busy <= 1'b1;
                    batch_start <= 1'b1;
                end

                MAC_RUN: begin
                    busy <= 1'b1;
                    mac_step <= 1'b1;
                    // 进入MAC_RUN首拍时，同时给batch_start用于PE内部同步
                    if (kn_counter == 9'b0) begin
                        batch_start <= 1'b1;
                    end

                    if (kn_counter == 9'd287) begin
                        kn_counter <= 9'b0;
                    end else begin
                        kn_counter <= kn_counter + 1;
                    end
                end

                BATCH_DONE: begin
                    busy <= 1'b1;
                    batch_done <= 1'b1;
                    output_counter <= output_counter + 1;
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
                    next_state = BATCH_START;
                end
            end

            BATCH_START: begin
                next_state = MAC_RUN;
            end

            MAC_RUN: begin
                if (kn_counter == 9'd287) begin
                    next_state = BATCH_DONE;
                end
            end

            BATCH_DONE: begin
                if (output_counter == 1'b1) begin
                    next_state = FRAME_DONE;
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
    assign output_idx = output_counter;
endmodule

