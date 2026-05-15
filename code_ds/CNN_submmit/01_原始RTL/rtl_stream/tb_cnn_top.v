`timescale 1ns/1ps

module tb_cnn_top;

parameter CLK_PERIOD = 10;
parameter INPUT_HEIGHT = 30;
parameter INPUT_WIDTH = 10;
parameter INPUT_SIZE = INPUT_HEIGHT * INPUT_WIDTH;
parameter WINDOW_COUNT = 8;
parameter WINDOW_ROWS = 20;
parameter WINDOW_COLS = 7;
parameter INPUT_STREAM_SIZE = WINDOW_COUNT * WINDOW_ROWS * WINDOW_COLS;
parameter BEATS_PER_FRAME = (WINDOW_ROWS * WINDOW_COLS) / 4;  // 35
parameter INPUT_TXT_FILE = "CNN_test_data/In/0.txt";
parameter EXPECTED_TXT_FILE = "CNN_test_data/Out/0.txt";
parameter ABS_TOL = 0.15;
parameter SIM_TIMEOUT_NS = 20000000;
parameter DEBUG_PRINT = 0;
parameter int TOTAL_SAMPLES = 496;   // CNN_test_data In/Out 样本数（README）

// =============================================================================
// DUT signals
// =============================================================================
reg          clk;
reg          rst_n;
reg          start;
reg  [255:0] input_data_wide;
reg          input_valid;
wire         input_ready;
wire [31:0]  output_data;
wire         output_valid;
reg          output_ready;
wire         fifo_full;
wire         fifo_empty;
wire         fifo_almost_full;
wire         fifo_almost_empty;
wire         irq_out;
reg          config_done;

// =============================================================================
// DUT instance
// =============================================================================
cnn_top u_cnn_top (
    .clk                (clk),
    .rst_n              (rst_n),
    .start              (start),
    .input_data_wide    (input_data_wide),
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

// =============================================================================
// Clock
// =============================================================================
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

// =============================================================================
// Variables
// =============================================================================
integer i, j;
integer row, col;
integer fd;
integer scan_ret;
integer parsed_value;
integer sample_id;
integer output_seen;
integer pe_valid_count;
integer fc_valid_count;
integer fc_batch_start_count;
integer fc_batch_done_count;
integer dump_fd;
real expected0, expected1;
real dut0, dut1;
real err0, err1;
real abs_tol;
integer pass;
integer run_all_en;
integer batch_quiet;
integer total_pass;
integer total_fail;
integer first_fail_id;
integer timeout_hit;
string input_file_path;
string expected_file_path;
reg [15:0] last_fc_word;
reg [31:0] last_sigmoid_word;
reg [7:0] test_data [0:INPUT_SIZE-1];
reg [7:0] input_stream_data [0:INPUT_STREAM_SIZE-1];

task dump_pipeline_data;
begin
    dump_fd = $fopen("sim_dump_conv1.txt", "w");
    if (dump_fd != 0) begin
        for (i = 0; i < 2560; i = i + 1)
            $fwrite(dump_fd, "%0d\n", $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[i]));
        $fclose(dump_fd);
    end

    dump_fd = $fopen("sim_dump_dw.txt", "w");
    if (dump_fd != 0) begin
        for (i = 0; i < 1152; i = i + 1)
            $fwrite(dump_fd, "%0d\n", $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[i]));
        $fclose(dump_fd);
    end

    dump_fd = $fopen("sim_dump_pw.txt", "w");
    if (dump_fd != 0) begin
        for (i = 0; i < 1152; i = i + 1)
            $fwrite(dump_fd, "%0d\n", 0);
        $fclose(dump_fd);
    end

    dump_fd = $fopen("sim_dump_flat.txt", "w");
    if (dump_fd != 0) begin
        for (i = 0; i < 288; i = i + 1)
            $fwrite(dump_fd, "%0d\n", $signed(u_cnn_top.u_fc_layer.u_input_buffer.buffer0[i]));
        $fclose(dump_fd);
    end

    dump_fd = $fopen("sim_dump_fc.txt", "w");
    if (dump_fd != 0) begin
        $fwrite(dump_fd, "%0d %0d\n", $signed(last_fc_word[7:0]), $signed(last_fc_word[15:8]));
        $fclose(dump_fd);
    end

    dump_fd = $fopen("sim_dump_sig.txt", "w");
    if (dump_fd != 0) begin
        $fwrite(dump_fd, "%0.6f %0.6f\n",
            $itor($signed(last_sigmoid_word[15:0])) / 32768.0,
            $itor($signed(last_sigmoid_word[31:16])) / 32768.0);
        $fclose(dump_fd);
    end
end
endtask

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
            test_data[row * INPUT_WIDTH + col] = parsed_value[7:0];
        end
    end
    $fclose(fd);
end
endtask

task load_expected_from_txt;
begin
    fd = $fopen(expected_file_path, "r");
    if (fd == 0) begin
        $display("ERROR: failed to open expected txt file: %0s", expected_file_path);
        $finish;
    end
    scan_ret = $fscanf(fd, "%f %f", expected0, expected1);
    if (scan_ret != 2) begin
        $display("ERROR: failed to parse expected txt file: %0s", expected_file_path);
        $fclose(fd);
        $finish;
    end
    $fclose(fd);
end
endtask

task build_input_stream;
integer g, wr_row, wr_col, row_base, col_base, src_row, src_col, src_idx, stream_idx;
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
                input_stream_data[stream_idx] = test_data[src_idx];
                stream_idx = stream_idx + 1;
            end
        end
    end
end
endtask

// =============================================================================
// Main test sequence
// =============================================================================
initial begin
    start = 1'b0;
    input_data_wide = 256'b0;
    input_valid = 1'b0;
    output_seen = 0;
    pe_valid_count = 0;
    fc_valid_count = 0;
    fc_batch_start_count = 0;
    fc_batch_done_count = 0;
    sample_id = 0;
    abs_tol = ABS_TOL;
    input_file_path = INPUT_TXT_FILE;
    expected_file_path = EXPECTED_TXT_FILE;
    last_fc_word = 16'b0;
    last_sigmoid_word = 32'b0;

    if ($value$plusargs("SAMPLE_ID=%d", sample_id)) begin end
    if ($value$plusargs("ABS_TOL=%f", abs_tol)) begin end
    if ($value$plusargs("IN_FILE=%s", input_file_path)) begin end
    if ($value$plusargs("EXP_FILE=%s", expected_file_path)) begin end

    @(posedge rst_n);
    #100;
    wait(config_done == 1'b1);

    load_input_from_txt();
    load_expected_from_txt();
    build_input_stream();

    // Start
    start = 1'b1;
    @(posedge clk);
    start = 1'b0;

    // Send wide input: 35 beats, each contains 4 bytes × 8 groups
    for (i = 0; i < BEATS_PER_FRAME; i = i + 1) begin
        @(posedge clk);
        input_valid = 1'b1;
        // Pack 4 bytes per group into 256-bit wide bus
        // Group g's data: input_stream_data[g*140 + i*4 + 0..3]
        for (j = 0; j < 8; j = j + 1) begin
            input_data_wide[j*32 +: 8]  = input_stream_data[j*140 + i*4 + 0];
            input_data_wide[j*32+8 +: 8]  = (i*4+1 < 140) ? input_stream_data[j*140 + i*4 + 1] : 8'd0;
            input_data_wide[j*32+16 +: 8] = (i*4+2 < 140) ? input_stream_data[j*140 + i*4 + 2] : 8'd0;
            input_data_wide[j*32+24 +: 8] = (i*4+3 < 140) ? input_stream_data[j*140 + i*4 + 3] : 8'd0;
        end

        if (!input_ready)
            @(posedge input_ready);
    end

    @(posedge clk);
    input_valid = 1'b0;

    if (DEBUG_PRINT) $display("DBG: wide input done, conv1_buf0[0..3]=%0d,%0d,%0d,%0d time=%0t",
        $signed(u_cnn_top.u_conv1_layer.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[0]),
        $signed(u_cnn_top.u_conv1_layer.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[1]),
        $signed(u_cnn_top.u_conv1_layer.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[2]),
        $signed(u_cnn_top.u_conv1_layer.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[3]),
        $time);

    // Wait for completion
    wait(u_cnn_top.fc_frame_done == 1'b1);
    wait(output_valid == 1'b1);
    @(negedge clk);
    output_seen = 1;

    dut0 = $itor($signed(output_data[15:0])) / 32768.0;
    dut1 = $itor($signed(output_data[31:16])) / 32768.0;
    err0 = (dut0 >= expected0) ? (dut0 - expected0) : (expected0 - dut0);
    err1 = (dut1 >= expected1) ? (dut1 - expected1) : (expected1 - dut1);
    pass = (err0 <= abs_tol && err1 <= abs_tol) ? 1 : 0;

    $display(
        "RESULT sample=%0d in=%0s exp=%0s dut0=%0.6f dut1=%0.6f exp0=%0.6f exp1=%0.6f err0=%0.6f err1=%0.6f tol=%0.6f pass=%0d pe_valid=%0d fc_valid=%0d fc_bs=%0d fc_bd=%0d",
        sample_id, input_file_path, expected_file_path,
        dut0, dut1, expected0, expected1, err0, err1, abs_tol, pass,
        pe_valid_count, fc_valid_count, fc_batch_start_count, fc_batch_done_count
    );

    dump_pipeline_data();

    #2000;
    $finish;
end

// =============================================================================
// Timing monitors
// =============================================================================
reg timing_start_seen;
reg timing_conv1_done;
reg timing_dw_started;
reg timing_dw_done;
reg timing_pw_started;
reg timing_pw_done;
reg timing_flat_done;
reg timing_fc_done;
initial begin
    timing_start_seen = 0;
    timing_conv1_done = 0;
    timing_dw_started = 0;
    timing_dw_done = 0;
    timing_pw_started = 0;
    timing_pw_done = 0;
    timing_flat_done = 0;
    timing_fc_done = 0;
end
always @(posedge clk) begin
    if (start && !timing_start_seen) begin
        timing_start_seen <= 1;
        $display("TIMING: start asserted at %0t (%0d cycles)", $time, $time/CLK_PERIOD);
    end
    if (u_cnn_top.input_distributor_frame_done && timing_start_seen && !timing_conv1_done)
        $display("TIMING: input_done at %0t (%0d cycles from start)", $time, ($time - 250)/CLK_PERIOD);
    if (u_cnn_top.depthwise_start && !timing_dw_started) begin
        timing_dw_started <= 1;
        $display("TIMING: dw_start at %0t (%0d cycles from start) [conv1_progress=%0d]",
            $time, ($time - 250)/CLK_PERIOD, u_cnn_top.conv1_progress);
    end
    if (u_cnn_top.conv1_frame_done && !timing_conv1_done) begin
        timing_conv1_done <= 1;
        $display("TIMING: conv1_done at %0t (%0d cycles from start)", $time, ($time - 250)/CLK_PERIOD);
    end
    if (u_cnn_top.pointwise_start && !timing_pw_started) begin
        timing_pw_started <= 1;
        $display("TIMING: pw_start at %0t (%0d cycles from start) [dw_progress=%0d]",
            $time, ($time - 250)/CLK_PERIOD, u_cnn_top.dw_progress);
    end
    if (u_cnn_top.depthwise_frame_done && !timing_dw_done) begin
        timing_dw_done <= 1;
        $display("TIMING: dw_done at %0t (%0d cycles from start)", $time, ($time - 250)/CLK_PERIOD);
    end
    if (u_cnn_top.pointwise_frame_done && !timing_pw_done) begin
        timing_pw_done <= 1;
        $display("TIMING: pw_done at %0t (%0d cycles from start)", $time, ($time - 250)/CLK_PERIOD);
    end
    if (u_cnn_top.pool_flatten_done && !timing_flat_done) begin
        timing_flat_done <= 1;
        $display("TIMING: flatten_done at %0t (%0d cycles from start)", $time, ($time - 250)/CLK_PERIOD);
    end
    if (u_cnn_top.fc_frame_done && !timing_fc_done) begin
        timing_fc_done <= 1;
        $display("TIMING: fc_done at %0t (%0d cycles from start)", $time, ($time - 250)/CLK_PERIOD);
    end
    if (output_valid && timing_fc_done)
        $display("TIMING: output_valid at %0t (%0d cycles from start)", $time, ($time - 250)/CLK_PERIOD);
end

// Wide stream debug counters
reg [11:0] dbg_pw_stream_cnt;
reg [9:0]  dbg_pool_out_cnt;
reg [9:0]  dbg_flat_cnt;
initial begin
    dbg_pw_stream_cnt = 0;
    dbg_pool_out_cnt = 0;
    dbg_flat_cnt = 0;
end
always @(posedge clk) begin
    if (u_cnn_top.pool_flatten_en) begin
        dbg_pw_stream_cnt <= dbg_pw_stream_cnt + 1;
        if (dbg_pw_stream_cnt < 4 || dbg_pw_stream_cnt == 35)
            $display("STREAM: pw_wide[%0d] point=%0d ch0=%0d time=%0t",
                dbg_pw_stream_cnt, u_cnn_top.pool_flatten_point,
                $signed(u_cnn_top.pool_flatten_data_wide[7:0]), $time);
    end
    if (u_cnn_top.pool_out_wr_en) begin
        dbg_pool_out_cnt <= dbg_pool_out_cnt + 1;
        if (dbg_pool_out_cnt < 4 || dbg_pool_out_cnt == 8)
            $display("STREAM: pool_out[%0d] pool_idx=%0d ch0=%0d time=%0t",
                dbg_pool_out_cnt, u_cnn_top.pool_out_pool_idx,
                $signed(u_cnn_top.pool_out_data_wide[7:0]), $time);
    end
    if (u_cnn_top.fc_in_wr_en) begin
        dbg_flat_cnt <= dbg_flat_cnt + 1;
        if (dbg_flat_cnt < 4 || dbg_flat_cnt == 8)
            $display("STREAM: flat[%0d] pool_idx=%0d time=%0t",
                dbg_flat_cnt, u_cnn_top.fc_in_pool_idx, $time);
    end
end

// =============================================================================
// Monitors
// =============================================================================
always @(posedge clk) begin
    if (output_valid) begin
        #0;
        if (DEBUG_PRINT) $display("INFO: output_valid, raw=0x%08h time=%0t", output_data, $time);
    end

    if (u_cnn_top.u_fc_layer.pe0_output_valid) begin
        pe_valid_count <= pe_valid_count + 1;
    end

    if (u_cnn_top.u_fc_layer.out_valid) begin
        fc_valid_count <= fc_valid_count + 1;
        last_fc_word <= u_cnn_top.fc_out_data;
    end

    if (u_cnn_top.u_fc_layer.ctrl_batch_start)
        fc_batch_start_count <= fc_batch_start_count + 1;
    if (u_cnn_top.u_fc_layer.ctrl_batch_done)
        fc_batch_done_count <= fc_batch_done_count + 1;

    if (u_cnn_top.conv1_frame_done) begin
        if (DEBUG_PRINT) $display("DBG: conv1_out ch0[0..7]=%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d time=%0t",
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[0]),
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[1]),
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[2]),
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[3]),
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[4]),
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[5]),
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[6]),
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[7]),
            $time);
    end

    if (u_cnn_top.pointwise_frame_done) begin
        if (DEBUG_PRINT) $display("DBG: pw_out ch0[0..7]=%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d time=%0t",
            $signed(u_cnn_top.pool_flatten_data_wide[7:0]),
            $signed(u_cnn_top.pool_flatten_data_wide[15:8]),
            $signed(u_cnn_top.pool_flatten_data_wide[23:16]),
            $signed(u_cnn_top.pool_flatten_data_wide[31:24]),
            $signed(u_cnn_top.pool_flatten_data_wide[39:32]),
            $signed(u_cnn_top.pool_flatten_data_wide[47:40]),
            $signed(u_cnn_top.pool_flatten_data_wide[55:48]),
            $signed(u_cnn_top.pool_flatten_data_wide[63:56]),
            $time);
    end

    if (u_cnn_top.sigmoid_out_valid) begin
        last_sigmoid_word <= u_cnn_top.sigmoid_out_data;
    end
end

// =============================================================================
// Watchdog
// =============================================================================
initial begin
    #SIM_TIMEOUT_NS;
    if (!output_seen) begin
        $display("TIMEOUT_DBG: pw_stream_cnt=%0d pool_out_cnt=%0d flat_cnt=%0d",
            dbg_pw_stream_cnt, dbg_pool_out_cnt, dbg_flat_cnt);
        $display("TIMEOUT_DBG: pool_flatten_done=%b fc_busy=%b fc_frame_done=%b",
            u_cnn_top.pool_flatten_done, u_cnn_top.fc_busy, u_cnn_top.fc_frame_done);
        dump_pipeline_data();
        $display("RESULT sample=%0d timeout=1 in=%0s exp=%0s pass=0 pe_valid=%0d fc_valid=%0d fc_bs=%0d fc_bd=%0d",
            sample_id, input_file_path, expected_file_path,
            pe_valid_count, fc_valid_count, fc_batch_start_count, fc_batch_done_count);
    end
    $finish;
end

endmodule
