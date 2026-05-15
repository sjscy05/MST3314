module depthwise_pe_core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [7:0]  ifmap_data,
    input  wire [7:0]  weight_data,
    input  wire [15:0] bias_data,
    input  wire        mac_step,
    input  wire        start,
    input  wire [4:0]  channel_id,
    input  wire [5:0]  output_point_idx,
    input  wire [3:0]  global_kn,
    input  wire [4:0]  quant_n,
    input  wire [15:0] quant_m0,
    output reg  [7:0]  output_data,
    output reg  [5:0]  output_point_idx_aligned,
    output reg         output_valid,
    input  wire        output_ready,
    output wire        pe_busy,
    output wire        pe_done
);
    localparam MAC_COUNT = 9;
    localparam IDLE      = 2'b00;
    localparam MAC_ACCUM = 2'b01;
    localparam POST_PROC = 2'b10;

    reg [1:0] state, next_state;
    reg [31:0] accumulator;
    reg [3:0]  mac_counter;
    reg [5:0]  point_idx_latched;
    reg [7:0]  ifmap_data_latched;
    reg [7:0]  weight_data_latched;
    reg signed [31:0] bias_extended;
    reg signed [31:0] relu_result;
    reg signed [47:0] quant_product;
    reg signed [31:0] quant_shifted;

    wire signed [15:0] mul_result;
    wire signed [31:0] mul_extended;

    assign mul_result = $signed(ifmap_data_latched) * $signed(weight_data_latched);
    assign mul_extended = $signed({{16{mul_result[15]}}, mul_result});

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    always @(*) begin
        next_state = state;
        case (state)
            IDLE:      if (start) next_state = MAC_ACCUM;
            MAC_ACCUM: if (mac_counter == MAC_COUNT - 1 && mac_step) next_state = POST_PROC;
            POST_PROC: next_state = IDLE;
            default:   next_state = IDLE;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mac_counter <= 4'b0;
            accumulator <= 32'b0;
            output_data <= 8'b0;
            point_idx_latched <= 6'b0;
            output_point_idx_aligned <= 6'b0;
            output_valid <= 1'b0;
            ifmap_data_latched <= 8'b0;
            weight_data_latched <= 8'b0;
        end else begin
            output_valid <= 1'b0;
            ifmap_data_latched <= ifmap_data;
            weight_data_latched <= weight_data;

            case (state)
                IDLE: begin
                    mac_counter <= 4'b0;
                    accumulator <= 32'b0;
                    if (start)
                        point_idx_latched <= output_point_idx;
                end

                MAC_ACCUM: begin
                    if (mac_step) begin
                        accumulator <= accumulator + mul_extended;
                        mac_counter <= mac_counter + 1;
                    end
                end

                POST_PROC: begin
                    bias_extended = $signed(accumulator) + $signed({{16{bias_data[15]}}, bias_data});
                    // Activation2: ReLU after Depthwise Conv
                    if (bias_extended < 0)
                        relu_result = 32'sd0;
                    else
                        relu_result = bias_extended;
                    quant_product = $signed(relu_result) * $signed(quant_m0);
                    quant_shifted = quant_product >>> quant_n;
                    if (quant_shifted > 32'sd127)
                        output_data <= 8'sd127;
                    else if (quant_shifted < -32'sd128)
                        output_data <= -8'sd128;
                    else
                        output_data <= quant_shifted[7:0];
                    output_point_idx_aligned <= point_idx_latched;
                    output_valid <= 1'b1;
                end
            endcase
        end
    end

    assign pe_busy = (state != IDLE);
    assign pe_done = output_valid;
endmodule
