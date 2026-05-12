`timescale 1ns/1ps

`include "rtl/conv1/conv1_layer.v"
`include "rtl/depthwise/depthwise_layer.v"
`include "rtl/pointwise/pointwise_layer.v"

module flatten (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [7:0]  in_data,
    input  wire        in_valid,
    output reg  [10:0] in_addr,
    output reg  [7:0]  out_data,
    output reg         out_wr_en,
    output reg  [8:0]  out_addr,
    output reg         done
);
localparam CHANNELS = 32;
localparam HEIGHT   = 18;
localparam WIDTH    = 2;
localparam POOL_H   = 9;
localparam POOL_W   = 1;
localparam TOTAL_INPUT = CHANNELS * HEIGHT * WIDTH;
localparam TOTAL_OUTPUT = CHANNELS * POOL_H * POOL_W;

reg [10:0] input_counter;
reg [8:0]  output_counter;
reg [7:0]  max_val;
reg [1:0]  pool_cnt;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        input_counter <= 11'b0;
        output_counter <= 9'b0;
        max_val <= 8'h80;
        pool_cnt <= 2'b0;
        out_data <= 8'b0;
        out_wr_en <= 1'b0;
        out_addr <= 9'b0;
        done <= 1'b0;
        in_addr <= 11'b0;
    end else begin
        out_wr_en <= 1'b0;
        done <= 1'b0;

        if (in_valid) begin
            if (pool_cnt == 2'b0) begin
                max_val <= ($signed(in_data) > 0) ? in_data : 8'b0;
            end else begin
                if ($signed(in_data) > $signed(max_val))
                    max_val <= in_data;
            end

            if (pool_cnt == 2'b11) begin
                pool_cnt <= 2'b0;
                out_data <= ($signed(in_data) > $signed(max_val)) ? (($signed(in_data) > 0) ? in_data : 8'b0) : max_val;
                out_wr_en <= 1'b1;
                out_addr <= output_counter;

                if (output_counter == TOTAL_OUTPUT - 1) begin
                    output_counter <= 9'b0;
                    done <= 1'b1;
                end else begin
                    output_counter <= output_counter + 1;
                end
            end else begin
                pool_cnt <= pool_cnt + 1;
            end

            if (input_counter == TOTAL_INPUT - 1) begin
                input_counter <= 11'b0;
            end else begin
                input_counter <= input_counter + 1;
                in_addr <= input_counter + 1;
            end
        end else begin
            in_addr <= input_counter;
        end
    end
end
endmodule

module tb_conv1_depthwise_pointwise_flatten;
    localparam integer SOURCE_ROWS = 30;
    localparam integer SOURCE_COLS = 10;
    localparam integer SOURCE_SIZE = SOURCE_ROWS * SOURCE_COLS;

    localparam integer WINDOW_ROWS = 20;
    localparam integer WINDOW_COLS = 7;
    localparam integer WINDOW_COUNT = 8;
    localparam integer INPUT_LOAD_COUNT = WINDOW_ROWS * WINDOW_COLS;

    localparam integer FLATTEN_OUTPUT_COUNT = 288;

    reg clk;
    reg rst_n;

    // Conv1 ports
    reg conv1_start;
    reg [7:0] conv1_ifmap_data;
    reg conv1_ifmap_wr_en;
    reg [8:0] conv1_ifmap_addr;
    reg [4:0] conv1_quant_n;
    reg [15:0] conv1_quant_m0;
    wire conv1_out_rd_en;
    wire [12:0] conv1_out_rd_addr;
    wire [255:0] conv1_out_rd_data;
    wire conv1_busy;
    wire conv1_frame_done;

    // Depthwise ports
    reg dw_start;
    reg [4:0] dw_quant_n;
    reg [15:0] dw_quant_m0;
    wire dw_out_rd_en;
    wire [10:0] dw_out_rd_addr;
    wire [7:0] dw_out_rd_data;
    wire dw_busy;
    wire dw_frame_done;
    wire dw_ifmap_rd_en;
    wire [12:0] dw_ifmap_addr;

    // Pointwise ports
    reg pw_start;
    reg [4:0] pw_quant_n;
    reg [15:0] pw_quant_m0;
    wire pw_ifmap_rd_en;
    wire [10:0] pw_ifmap_addr;
    wire pw_out_rd_en;
    wire [10:0] pw_out_rd_addr;
    wire [7:0] pw_out_rd_data;
    wire pw_busy;
    wire pw_frame_done;

    // Flatten ports
    reg flatten_stream_en;
    wire [7:0] flatten_in_data;
    wire        flatten_in_valid;
    wire [10:0] flatten_in_addr;
    wire [7:0] flatten_out_data;
    wire        flatten_out_wr_en;
    wire [8:0]  flatten_out_addr;
    wire        flatten_done;

    // Input preload memories
    reg signed [7:0] source_mem [0:SOURCE_SIZE-1];
    reg signed [7:0] selected_mem [0:WINDOW_COUNT-1][0:INPUT_LOAD_COUNT-1];
    reg signed [7:0] expected_flatten [0:FLATTEN_OUTPUT_COUNT-1];

    integer input_fd;
    integer exp_fd;
    integer i;
    integer ch;
    integer row;
    integer col;
    integer window_idx;
    integer row_base;
    integer col_base;
    integer src_idx;
    integer tmp;
    integer scan_ret;
    integer parsed_value;
    integer flatten_count;
    integer mismatch_count;
    integer compare_count;
    integer expected_value;
    integer actual_value;
    integer x_seen_conv1_to_dw;
    integer x_seen_dw_to_pw;
    integer x_seen_pw_to_flatten;
    integer flatten_print_count;

    // Conv1 -> DW direct connection
    assign conv1_out_rd_en = dw_ifmap_rd_en;
    assign conv1_out_rd_addr = dw_ifmap_addr;

    // DW -> PW direct connection
    assign dw_out_rd_en = pw_ifmap_rd_en;
    assign dw_out_rd_addr = pw_ifmap_addr;

    // PW -> Flatten direct connection
    assign pw_out_rd_en = flatten_stream_en;
    assign pw_out_rd_addr = flatten_in_addr;
    assign flatten_in_valid = flatten_stream_en;
    assign flatten_in_data = pw_out_rd_data;

    conv1_layer u_conv1 (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (conv1_start),
        .ifmap_data (conv1_ifmap_data),
        .ifmap_wr_en(conv1_ifmap_wr_en),
        .ifmap_group_sel(3'd0),
        .ifmap_addr (conv1_ifmap_addr),
        .quant_n    (conv1_quant_n),
        .quant_m0   (conv1_quant_m0),
        .out_rd_en  (conv1_out_rd_en),
        .out_rd_addr(conv1_out_rd_addr),
        .out_rd_data(conv1_out_rd_data),
        .busy       (conv1_busy),
        .frame_done (conv1_frame_done)
    );

    depthwise_layer u_depthwise (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (dw_start),
        .ifmap_data (conv1_out_rd_data),
        .ifmap_rd_en(dw_ifmap_rd_en),
        .ifmap_addr (dw_ifmap_addr),
        .quant_n    (dw_quant_n),
        .quant_m0   (dw_quant_m0),
        .out_rd_en  (dw_out_rd_en),
        .out_rd_addr(dw_out_rd_addr),
        .out_rd_data(dw_out_rd_data),
        .busy       (dw_busy),
        .frame_done (dw_frame_done)
    );

    pointwise_layer u_pointwise (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (pw_start),
        .ifmap_data (dw_out_rd_data),
        .ifmap_rd_en(pw_ifmap_rd_en),
        .ifmap_addr (pw_ifmap_addr),
        .quant_n    (pw_quant_n),
        .quant_m0   (pw_quant_m0),
        .out_rd_en  (pw_out_rd_en),
        .out_rd_addr(pw_out_rd_addr),
        .out_rd_data(pw_out_rd_data),
        .busy       (pw_busy),
        .frame_done (pw_frame_done)
    );

    flatten u_flatten (
        .clk        (clk),
        .rst_n      (rst_n),
        .in_data    (flatten_in_data),
        .in_valid   (flatten_in_valid),
        .in_addr    (flatten_in_addr),
        .out_data   (flatten_out_data),
        .out_wr_en  (flatten_out_wr_en),
        .out_addr   (flatten_out_addr),
        .done       (flatten_done)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            flatten_stream_en <= 1'b0;
        end else if (pw_frame_done) begin
            flatten_stream_en <= 1'b1;
        end else if (flatten_done) begin
            flatten_stream_en <= 1'b0;
        end
    end

    task load_input_and_select_windows;
    begin
        input_fd = $fopen("CNN_test_data/Test/Input.txt", "r");
        if (input_fd == 0) begin
            $display("ERROR: cannot open CNN_test_data/Test/Input.txt");
            $finish;
        end

        for (i = 0; i < SOURCE_SIZE; i = i + 1) begin
            scan_ret = $fscanf(input_fd, "%d", tmp);
            if (scan_ret != 1) begin
                $display("ERROR: Input.txt parse failed at index %0d", i);
                $finish;
            end
            source_mem[i] = tmp[7:0];
        end
        $fclose(input_fd);

        for (window_idx = 0; window_idx < WINDOW_COUNT; window_idx = window_idx + 1) begin
            row_base = (window_idx < 4) ? 0 : 10;
            col_base = window_idx % 4;
            for (row = 0; row < WINDOW_ROWS; row = row + 1) begin
                for (col = 0; col < WINDOW_COLS; col = col + 1) begin
                    src_idx = (row_base + row) * SOURCE_COLS + (col_base + col);
                    selected_mem[window_idx][row*WINDOW_COLS + col] = source_mem[src_idx];
                end
            end
        end
    end
    endtask

    task preload_conv1_input_buffers;
    begin
        for (i = 0; i < INPUT_LOAD_COUNT; i = i + 1) begin
            u_conv1.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[i] = selected_mem[0][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer1[i] = selected_mem[0][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[1].u_input_buffer.buffer0[i] = selected_mem[1][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[1].u_input_buffer.buffer1[i] = selected_mem[1][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[2].u_input_buffer.buffer0[i] = selected_mem[2][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[2].u_input_buffer.buffer1[i] = selected_mem[2][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[3].u_input_buffer.buffer0[i] = selected_mem[3][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[3].u_input_buffer.buffer1[i] = selected_mem[3][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[4].u_input_buffer.buffer0[i] = selected_mem[4][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[4].u_input_buffer.buffer1[i] = selected_mem[4][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[5].u_input_buffer.buffer0[i] = selected_mem[5][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[5].u_input_buffer.buffer1[i] = selected_mem[5][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[6].u_input_buffer.buffer0[i] = selected_mem[6][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[6].u_input_buffer.buffer1[i] = selected_mem[6][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[7].u_input_buffer.buffer0[i] = selected_mem[7][i];
            u_conv1.INPUT_BUFFER_GROUP_INST[7].u_input_buffer.buffer1[i] = selected_mem[7][i];
        end
    end
    endtask

    task load_expected_flatten;
    begin
        exp_fd = $fopen("CNN_test_data/Test/Out_Flatten.txt", "r");
        if (exp_fd == 0) begin
            $display("ERROR: cannot open CNN_test_data/Test/Out_Flatten.txt");
            $finish;
        end

        for (i = 0; i < FLATTEN_OUTPUT_COUNT; i = i + 1) begin
            scan_ret = $fscanf(exp_fd, "%d", parsed_value);
            if (scan_ret != 1) begin
                $display("ERROR: Out_Flatten.txt parse failed at index %0d", i);
                $finish;
            end
            expected_flatten[i] = parsed_value;
        end
        $fclose(exp_fd);
    end
    endtask

    initial begin
        rst_n = 1'b0;
        conv1_start = 1'b0;
        conv1_ifmap_data = 8'd0;
        conv1_ifmap_wr_en = 1'b0;
        conv1_ifmap_addr = 9'd0;
        conv1_quant_n = 5'd14;
        conv1_quant_m0 = 16'd111;

        dw_start = 1'b0;
        dw_quant_n = 5'd11;
        dw_quant_m0 = 16'd59;

        pw_start = 1'b0;
        pw_quant_n = 5'd13;
        pw_quant_m0 = 16'd69;
        flatten_stream_en = 1'b0;

        flatten_count = 0;
        mismatch_count = 0;
        compare_count = 0;
        flatten_print_count = 0;
        x_seen_conv1_to_dw = 0;
        x_seen_dw_to_pw = 0;
        x_seen_pw_to_flatten = 0;

        load_input_and_select_windows();
        load_expected_flatten();

        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        preload_conv1_input_buffers();

        conv1_start = 1'b1;
        @(posedge clk);
        conv1_start = 1'b0;
        wait (conv1_frame_done == 1'b1);
        @(posedge clk);

        dw_start = 1'b1;
        @(posedge clk);
        dw_start = 1'b0;
        wait (dw_frame_done == 1'b1);
        @(posedge clk);

        pw_start = 1'b1;
        @(posedge clk);
        pw_start = 1'b0;
        wait (pw_frame_done == 1'b1);
        @(posedge clk);

        wait (flatten_done == 1'b1);
        @(posedge clk);

        #200;
        if (mismatch_count == 0 && compare_count == FLATTEN_OUTPUT_COUNT) begin
            $display("FLATTEN TB PASS: matched Out_Flatten.txt (%0d values)", compare_count);
        end else begin
            $display("FLATTEN TB FAIL: mismatches=%0d/%0d", mismatch_count, compare_count);
        end
        $finish;
    end

    always @(posedge clk) begin
        #0;
        if (!x_seen_conv1_to_dw && dw_ifmap_rd_en && (^conv1_out_rd_data === 1'bx)) begin
            x_seen_conv1_to_dw <= 1;
            $display("XTRACE: first X at conv1->depthwise path time=%0t", $time);
        end
        if (!x_seen_dw_to_pw && pw_ifmap_rd_en && (^dw_out_rd_data === 1'bx)) begin
            x_seen_dw_to_pw <= 1;
            $display("XTRACE: first X at depthwise->pointwise path time=%0t", $time);
        end
        if (!x_seen_pw_to_flatten && flatten_stream_en && (^pw_out_rd_data === 1'bx)) begin
            x_seen_pw_to_flatten <= 1;
            $display("XTRACE: first X at pointwise->flatten path time=%0t", $time);
        end

        if (flatten_out_wr_en) begin
            actual_value = $signed(flatten_out_data);
            expected_value = expected_flatten[flatten_count];
            compare_count = compare_count + 1;

            if (flatten_out_addr !== flatten_count[8:0]) begin
                mismatch_count = mismatch_count + 1;
                if (mismatch_count <= 20) begin
                    $display("FLATTEN Addr Mismatch[%0d]: exp_addr=%0d act_addr=%0d exp=%0d act=%0d",
                        mismatch_count, flatten_count, flatten_out_addr, expected_value, actual_value);
                end
            end else if (actual_value !== expected_value) begin
                mismatch_count = mismatch_count + 1;
                if (mismatch_count <= 20) begin
                    $display("FLATTEN Mismatch[%0d]: addr=%0d exp=%0d act=%0d",
                        mismatch_count, flatten_count, expected_value, actual_value);
                end
            end

            if (flatten_print_count < 16) begin
                flatten_print_count = flatten_print_count + 1;
                $display("DBG_FLATTEN[%0d]: addr=%0d data=%0d time=%0t",
                    flatten_print_count,
                    flatten_out_addr,
                    actual_value,
                    $time);
            end

            flatten_count = flatten_count + 1;
        end
    end

    always @(posedge clk) begin
        if (conv1_frame_done) begin
            $display("DBG: conv1_frame_done time=%0t", $time);
        end
        if (dw_frame_done) begin
            $display("DBG: depthwise_frame_done time=%0t", $time);
        end
        if (pw_frame_done) begin
            $display("DBG: pointwise_frame_done time=%0t", $time);
        end
        if (flatten_done) begin
            $display("DBG: flatten_done time=%0t", $time);
        end
    end
endmodule
