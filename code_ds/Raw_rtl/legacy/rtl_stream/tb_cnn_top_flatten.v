`timescale 1ns/1ps

`include "rtl/cnn_top.v"

module tb_cnn_top_flatten;
    parameter CLK_PERIOD = 10;
    parameter INPUT_HEIGHT = 30;
    parameter INPUT_WIDTH = 10;
    parameter INPUT_SIZE = INPUT_HEIGHT * INPUT_WIDTH;
    parameter WINDOW_COUNT = 8;
    parameter WINDOW_ROWS = 20;
    parameter WINDOW_COLS = 7;
    parameter INPUT_STREAM_SIZE = WINDOW_COUNT * WINDOW_ROWS * WINDOW_COLS;
    parameter INPUT_TXT_FILE = "CNN_test_data/Test/Input.txt";
    parameter EXPECTED_FLATTEN_FILE = "CNN_test_data/Test/Out_Flatten.txt";
    parameter SIM_TIMEOUT_NS = 20000000;

    reg         clk;
    reg         rst_n;
    reg         start;
    reg  [7:0]  input_data;
    reg         input_valid;
    wire        input_ready;
    wire [31:0] output_data;
    wire        output_valid;
    reg         output_ready;
    wire        fifo_full;
    wire        fifo_empty;
    wire        fifo_almost_full;
    wire        fifo_almost_empty;
    wire        irq_out;
    reg         config_done;

    cnn_top u_cnn_top (
        .clk                (clk),
        .rst_n              (rst_n),
        .start              (start),
        .input_data         (input_data),
        .input_valid        (input_valid),
        .input_ready        (input_ready),
        .output_data        (output_data),
        .output_valid       (output_valid),
        .output_ready       (output_ready),
        .fifo_full          (fifo_full),
        .fifo_empty         (fifo_empty),
        .fifo_almost_full   (fifo_almost_full),
        .fifo_almost_empty  (fifo_almost_empty),
        .irq_out            (irq_out),
        .config_done        (config_done)
    );

    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    initial begin
        rst_n = 1'b0;
        config_done = 1'b0;
        output_ready = 1'b1;
        #100;
        rst_n = 1'b1;
        #50;
        config_done = 1'b1;
    end

    integer i;
    integer row;
    integer col;
    integer fd;
    integer scan_ret;
    integer parsed_value;
    integer sample_id;
    integer flatten_count;
    integer mismatch_count;
    integer compare_count;
    reg signed [31:0] expected_flatten [0:287];
    reg [7:0] input_values [0:INPUT_SIZE-1];
    reg [7:0] input_stream_data [0:INPUT_STREAM_SIZE-1];
    integer expected_value;
    integer actual_value;
    integer fc_in_print_count;
    integer pw_to_flatten_x_seen;
    integer flatten_out_x_seen;
    integer conv1_to_dw_x_seen;
    integer dw_to_pw_x_seen;
    string input_file_path;
    string expected_file_path;

    task load_input_from_txt;
    begin
        fd = $fopen(input_file_path, "r");
        if (fd == 0) begin
            $display("ERROR: failed to open input txt file: %0s", input_file_path);
            $finish;
        end

        for (row = 0; row < INPUT_HEIGHT; row = row + 1) begin
            for (col = 0; col < INPUT_WIDTH; col = col + 1) begin
                scan_ret = $fscanf(fd, "%d", parsed_value);
                if (scan_ret != 1) begin
                    $display("ERROR: failed to parse input txt at row=%0d col=%0d", row, col);
                    $fclose(fd);
                    $finish;
                end
                input_values[row * INPUT_WIDTH + col] = parsed_value[7:0];
            end
        end

        $fclose(fd);
    end
    endtask

    task build_input_stream;
    integer g;
    integer wr_row;
    integer wr_col;
    integer row_base;
    integer col_base;
    integer src_row;
    integer src_col;
    integer src_idx;
    integer stream_idx;
    begin
        stream_idx = 0;
        for (g = 0; g < WINDOW_COUNT; g = g + 1) begin
            row_base = (g < 4) ? 0 : 10;
            col_base = g % 4;
            for (wr_row = 0; wr_row < WINDOW_ROWS; wr_row = wr_row + 1) begin
                for (wr_col = 0; wr_col < WINDOW_COLS; wr_col = wr_col + 1) begin
                    src_row = row_base + wr_row;
                    src_col = col_base + wr_col;
                    src_idx = src_row * INPUT_WIDTH + src_col;
                    input_stream_data[stream_idx] = input_values[src_idx];
                    stream_idx = stream_idx + 1;
                end
            end
        end
    end
    endtask

    task load_expected_flatten_from_txt;
    begin
        fd = $fopen(expected_file_path, "r");
        if (fd == 0) begin
            $display("ERROR: failed to open expected txt file: %0s", expected_file_path);
            $finish;
        end

        for (i = 0; i < 288; i = i + 1) begin
            scan_ret = $fscanf(fd, "%d", parsed_value);
            if (scan_ret != 1) begin
                $display("ERROR: failed to parse expected flatten txt at idx=%0d", i);
                $fclose(fd);
                $finish;
            end
            expected_flatten[i] = parsed_value;
        end

        $fclose(fd);
    end
    endtask

    initial begin
        start = 1'b0;
        input_data = 8'b0;
        input_valid = 1'b0;
        flatten_count = 0;
        mismatch_count = 0;
        compare_count = 0;
        fc_in_print_count = 0;
        pw_to_flatten_x_seen = 0;
        flatten_out_x_seen = 0;
        conv1_to_dw_x_seen = 0;
        dw_to_pw_x_seen = 0;
        input_file_path = INPUT_TXT_FILE;
        expected_file_path = EXPECTED_FLATTEN_FILE;

        if ($value$plusargs("IN_FILE=%s", input_file_path)) begin
        end
        if ($value$plusargs("EXP_FILE=%s", expected_file_path)) begin
        end

        @(posedge rst_n);
        #100;
        wait(config_done == 1'b1);

        load_input_from_txt();
        load_expected_flatten_from_txt();
        build_input_stream();

        start = 1'b1;
        @(posedge clk);
        start = 1'b0;

        for (i = 0; i < INPUT_STREAM_SIZE; i = i + 1) begin
            @(posedge clk);
            input_valid = 1'b1;
            input_data = input_stream_data[i];
            if (!input_ready) begin
                @(posedge input_ready);
            end
        end

        @(posedge clk);
        input_valid = 1'b0;

        wait(u_cnn_top.pool_flatten_done == 1'b1);
        @(posedge clk);

        #2000;

        if (mismatch_count == 0 && compare_count == 288) begin
            $display("FLATTEN TB PASS: matched Out_Flatten.txt (%0d values)", compare_count);
        end else begin
            $display("FLATTEN TB FAIL: mismatches=%0d/%0d", mismatch_count, compare_count);
        end

        $finish;
    end

    always @(posedge clk) begin
        #0;
        if (!dw_to_pw_x_seen && u_cnn_top.pointwise_ifmap_rd_en && (^u_cnn_top.pointwise_ifmap_data === 1'bx)) begin
            dw_to_pw_x_seen <= 1;
            $display("XTRACE: first X at depthwise->pointwise path time=%0t", $time);
        end

        if (!pw_to_flatten_x_seen && u_cnn_top.pool_flatten_en && (^u_cnn_top.pool_flatten_data === 1'bx)) begin
            pw_to_flatten_x_seen <= 1;
            $display("XTRACE: first X at pointwise->flatten path time=%0t", $time);
        end

        if (!flatten_out_x_seen && u_cnn_top.fc_in_wr_en && (^u_cnn_top.fc_in_data === 1'bx)) begin
            flatten_out_x_seen <= 1;
            $display("XTRACE: first X at flatten output time=%0t", $time);
        end

        if (!conv1_to_dw_x_seen && u_cnn_top.depthwise_ifmap_rd_en && (^u_cnn_top.depthwise_ifmap_data === 1'bx)) begin
            conv1_to_dw_x_seen <= 1;
            $display("XTRACE: first X at conv1->depthwise path time=%0t", $time);
        end

        if (u_cnn_top.fc_in_wr_en) begin
            actual_value = $signed(u_cnn_top.fc_in_data);
            expected_value = expected_flatten[flatten_count];
            compare_count = compare_count + 1;
            if (u_cnn_top.fc_in_addr !== flatten_count[8:0]) begin
                mismatch_count = mismatch_count + 1;
                if (mismatch_count <= 20) begin
                    $display("FLATTEN Addr Mismatch[%0d]: exp_addr=%0d act_addr=%0d data=%0d exp=%0d",
                        mismatch_count, flatten_count, u_cnn_top.fc_in_addr, actual_value, expected_value);
                end
            end else if (actual_value !== expected_value) begin
                mismatch_count = mismatch_count + 1;
                if (mismatch_count <= 20) begin
                    $display("FLATTEN Mismatch[%0d]: addr=%0d exp=%0d act=%0d",
                        mismatch_count, flatten_count, expected_value, actual_value);
                end
            end

            if (fc_in_print_count < 12) begin
                fc_in_print_count = fc_in_print_count + 1;
                $display("DBG_FLATTEN[%0d]: addr=%0d data=%0d time=%0t",
                    fc_in_print_count,
                    u_cnn_top.fc_in_addr,
                    actual_value,
                    $time);
            end

            flatten_count = flatten_count + 1;
        end
    end

    always @(posedge clk) begin
        if (u_cnn_top.conv1_frame_done) begin
            $display("DBG: conv1_frame_done time=%0t", $time);
        end
        if (u_cnn_top.depthwise_frame_done) begin
            $display("DBG: depthwise_frame_done time=%0t", $time);
        end
        if (u_cnn_top.pointwise_frame_done) begin
            $display("DBG: pointwise_frame_done time=%0t", $time);
        end
        if (u_cnn_top.pool_flatten_done) begin
            $display("DBG: flatten_done time=%0t", $time);
        end
    end

    initial begin
        #SIM_TIMEOUT_NS;
        $display("ERROR: simulation timeout");
        $finish;
    end
endmodule
