// =============================================================================
// Input Distributor (32B/cycle Wide Interface)
// Accepts 256-bit input (8 groups × 4 bytes) per cycle.
// Writes to all 8 Conv1 input buffer groups simultaneously.
// Total: 35 cycles for 1120 bytes (140 bytes × 8 groups).
// =============================================================================

module input_distributor (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,

    // Wide input stream (32 bytes per cycle)
    input  wire [255:0] input_data_wide,
    input  wire        input_valid,
    output reg         input_ready,

    // 8 groups wide write port
    output reg  [255:0] ifmap_data_bus,    // 8 groups × 32 bits
    output reg  [7:0]   ifmap_wr_en_bus,   // per-group write enable
    output reg  [8:0]   ifmap_base_addr,   // shared base address (0,4,8,...,136)

    // Status
    output reg         busy,
    output reg         frame_done,
    output reg         data_valid,
    output reg  [2:0]  error_code
);

localparam WINDOW_COUNT  = 8;
localparam WINDOW_ROWS   = 20;
localparam WINDOW_COLS   = 7;
localparam BYTES_PER_GROUP = WINDOW_ROWS * WINDOW_COLS;  // 140
localparam BEATS_PER_FRAME = BYTES_PER_GROUP / 4;        // 35
localparam TOTAL_PIXELS  = WINDOW_COUNT * BYTES_PER_GROUP;

localparam IDLE       = 3'd0;
localparam RECEIVING  = 3'd1;
localparam COMPLETING = 3'd2;
localparam WAIT_NEXT  = 3'd3;
localparam ERROR      = 3'd4;

reg [2:0] state, next_state;
reg [5:0] beat_count;
reg [15:0] timeout_counter;

localparam TIMEOUT_LIMIT = 10000;

wire receive_last_beat = (state == RECEIVING) && input_valid && input_ready
                         && (beat_count == BEATS_PER_FRAME - 1);

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) state <= IDLE;
    else        state <= next_state;
end

always @(*) begin
    next_state = state;
    case (state)
        IDLE:       if (start) next_state = RECEIVING;
        RECEIVING:  if (receive_last_beat) next_state = COMPLETING;
                    else if (timeout_counter >= TIMEOUT_LIMIT) next_state = ERROR;
        COMPLETING: next_state = WAIT_NEXT;
        WAIT_NEXT:  if (start) next_state = RECEIVING;
                    else       next_state = IDLE;
        ERROR:      next_state = ERROR;
        default:    next_state = IDLE;
    endcase
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        beat_count      <= 6'd0;
        timeout_counter <= 16'd0;
    end else begin
        case (state)
            IDLE, COMPLETING, WAIT_NEXT: begin
                beat_count      <= 6'd0;
                timeout_counter <= 16'd0;
            end
            RECEIVING: begin
                if (input_valid && input_ready) begin
                    if (!receive_last_beat)
                        beat_count <= beat_count + 1'b1;
                    timeout_counter <= 16'd0;
                end else if (input_ready) begin
                    timeout_counter <= timeout_counter + 1'b1;
                end
            end
        endcase
    end
end

// Combinational output
always @(*) begin
    input_ready     = 1'b0;
    ifmap_wr_en_bus = 8'b0;
    ifmap_base_addr = 9'd0;
    ifmap_data_bus  = 256'b0;
    data_valid      = 1'b0;

    case (state)
        RECEIVING: begin
            input_ready     = 1'b1;
            ifmap_wr_en_bus = input_valid ? 8'hFF : 8'h00;
            ifmap_base_addr = {beat_count, 2'b00};  // beat_count * 4
            ifmap_data_bus  = input_data_wide;
            data_valid      = input_valid;
        end
    endcase
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        busy       <= 1'b0;
        frame_done <= 1'b0;
        error_code <= 3'b000;
    end else begin
        busy       <= (state != IDLE);
        frame_done <= (state == COMPLETING);
        case (state)
            ERROR:     error_code <= 3'b001;
            RECEIVING: error_code <= (timeout_counter >= TIMEOUT_LIMIT) ? 3'b001 : 3'b000;
            default:   error_code <= 3'b000;
        endcase
    end
end

endmodule
