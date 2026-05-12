// =============================================================================
// 功能说明
// =============================================================================
`timescale 1ns/1ps

module tb_cnn_top;

// =============================================================================
// 功能说明
// =============================================================================
parameter CLK_PERIOD = 10; // 功能说明
parameter INPUT_HEIGHT = 30;
parameter INPUT_WIDTH = 10;
parameter INPUT_SIZE = INPUT_HEIGHT * INPUT_WIDTH;
parameter WINDOW_COUNT = 8;
parameter WINDOW_ROWS = 20;
parameter WINDOW_COLS = 7;
parameter INPUT_STREAM_SIZE = WINDOW_COUNT * WINDOW_ROWS * WINDOW_COLS;
parameter INPUT_TXT_FILE = "CNN_test_data/In/0.txt";
parameter EXPECTED_TXT_FILE = "CNN_test_data/Out/0.txt";
parameter ABS_TOL = 0.15;
parameter SIM_TIMEOUT_NS = 20000000; // 计数与时序相关说明
parameter DEBUG_PRINT = 0;

// =============================================================================
// 功能说明
// =============================================================================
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

// =============================================================================
// 功能说明
// =============================================================================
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

// =============================================================================
// 计数与时序说明
// =============================================================================
initial begin
    clk = 1'b0;
    forever #(CLK_PERIOD/2) clk = ~clk;
end

// =============================================================================
// 功能说明
// =============================================================================
initial begin
    rst_n = 1'b0;
    config_done = 1'b0;
    output_ready = 1'b1; // 输出相关说明
    #100;
    rst_n = 1'b1;
    #50;
    config_done = 1'b1; // 功能说明
end

// =============================================================================
// 功能说明
// =============================================================================
integer i;
integer row;
integer col;
integer fd;
integer scan_ret;
integer parsed_value;
integer sample_id;
integer output_seen;
integer pe_valid_count;
integer fc_valid_count;
integer fc_batch_start_count;
integer fc_batch_done_count;
integer x_seen_dw_to_pw;
integer x_seen_pw_to_flatten;
integer x_seen_flatten_out;
integer x_seen_fc_in;
integer x_seen_conv1_to_dw;
integer x_seen_pw_inbuf;
integer x_seen_pw_pe;
integer fc_in_print_count;
integer conv1_mac_print_count;
integer conv1_pe_print_count;
integer fc_pe_print_count;
integer sigmoid_print_count;
integer dump_fd;
integer pw_out_print_count;
integer conv1_wr_print_count;
integer pw_wr_print_count;
integer pw_pe_group_print_count;
integer pw_in_print_count;
integer pw_bs_print_count;
integer pw_wait_stall_count;
integer dw_out_print_count;
integer dw_wr_print_count;
integer t_conv1_s;
integer t_conv1_e;
integer t_dw_s;
integer t_dw_e;
integer t_pw_s;
integer t_pw_e;
integer t_pool_s;
integer t_pool_e;
integer t_flat_s;
integer t_flat_e;
integer t_fc_s;
integer t_fc_e;
integer t_sig_s;
integer t_sig_e;
real expected0;
real expected1;
real dut0;
real dut1;
real err0;
real err1;
real abs_tol;
integer pass;
string input_file_path;
string expected_file_path;
reg [15:0] last_fc_word;
reg [31:0] last_sigmoid_word;
reg [7:0] test_data [0:INPUT_SIZE-1]; // 输入相关说明
reg [7:0] input_stream_data [0:INPUT_STREAM_SIZE-1];

task dump_pipeline_data;
begin
    // conv1输出: 32*20*4 = 2560
    dump_fd = $fopen("sim_dump_conv1.txt", "w");
    if (dump_fd != 0) begin
        for (i = 0; i < 2560; i = i + 1) begin
            $fwrite(dump_fd, "%0d\n", $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[i]));
        end
        $fclose(dump_fd);
    end

    // depthwise输出: 32*18*2 = 1152
    dump_fd = $fopen("sim_dump_dw.txt", "w");
    if (dump_fd != 0) begin
        for (i = 0; i < 1152; i = i + 1) begin
            $fwrite(dump_fd, "%0d\n", $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[i]));
        end
        $fclose(dump_fd);
    end

    // pointwise输出: 32*18*2 = 1152
    dump_fd = $fopen("sim_dump_pw.txt", "w");
    if (dump_fd != 0) begin
        for (i = 0; i < 1152; i = i + 1) begin
            $fwrite(dump_fd, "%0d\n", $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[i]));
        end
        $fclose(dump_fd);
    end

    // flatten输出（即FC输入缓冲）: 288
    dump_fd = $fopen("sim_dump_flat.txt", "w");
    if (dump_fd != 0) begin
        for (i = 0; i < 288; i = i + 1) begin
            $fwrite(dump_fd, "%0d\n", $signed(u_cnn_top.u_fc_layer.u_input_buffer.buffer0[i]));
        end
        $fclose(dump_fd);
    end

    // FC最终打包输出（低字节类别0，高字节类别1）
    dump_fd = $fopen("sim_dump_fc.txt", "w");
    if (dump_fd != 0) begin
        $fwrite(dump_fd, "%0d %0d\n", $signed(last_fc_word[7:0]), $signed(last_fc_word[15:8]));
        $fclose(dump_fd);
    end

    // Sigmoid输出（Q15）与浮点换算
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
                input_stream_data[stream_idx] = test_data[src_idx];
                stream_idx = stream_idx + 1;
            end
        end
    end
end
endtask

initial begin
    // 功能说明
    start = 1'b0;
    input_data = 8'b0;
    input_valid = 1'b0;
    output_seen = 0;
    pe_valid_count = 0;
    fc_valid_count = 0;
    fc_batch_start_count = 0;
    fc_batch_done_count = 0;
    x_seen_dw_to_pw = 0;
    x_seen_pw_to_flatten = 0;
    x_seen_flatten_out = 0;
    x_seen_fc_in = 0;
    x_seen_conv1_to_dw = 0;
    x_seen_pw_inbuf = 0;
    x_seen_pw_pe = 0;
    fc_in_print_count = 0;
    conv1_mac_print_count = 0;
    conv1_pe_print_count = 0;
    fc_pe_print_count = 0;
    sigmoid_print_count = 0;
    pw_out_print_count = 0;
    conv1_wr_print_count = 0;
    pw_wr_print_count = 0;
    pw_pe_group_print_count = 0;
    pw_in_print_count = 0;
    pw_bs_print_count = 0;
    pw_wait_stall_count = 0;
    dw_out_print_count = 0;
    dw_wr_print_count = 0;
    sample_id = 0;
    abs_tol = ABS_TOL;
    input_file_path = INPUT_TXT_FILE;
    expected_file_path = EXPECTED_TXT_FILE;
    last_fc_word = 16'b0;
    last_sigmoid_word = 32'b0;
    t_conv1_s = -1;
    t_conv1_e = -1;
    t_dw_s = -1;
    t_dw_e = -1;
    t_pw_s = -1;
    t_pw_e = -1;
    t_pool_s = -1;
    t_pool_e = -1;
    t_flat_s = -1;
    t_flat_e = -1;
    t_fc_s = -1;
    t_fc_e = -1;
    t_sig_s = -1;
    t_sig_e = -1;

    if ($value$plusargs("SAMPLE_ID=%d", sample_id)) begin
    end
    if ($value$plusargs("ABS_TOL=%f", abs_tol)) begin
    end
    if ($value$plusargs("IN_FILE=%s", input_file_path)) begin
    end
    if ($value$plusargs("EXP_FILE=%s", expected_file_path)) begin
    end
    
    // 功能说明
    @(posedge rst_n);
    #100;
    wait(config_done == 1'b1);
    
    // 功能说明
    load_input_from_txt();
    load_expected_from_txt();
    build_input_stream();
    
    // 开始计算
    start = 1'b1;
    @(posedge clk);
    start = 1'b0;
    
    // 功能说明
    for (i = 0; i < INPUT_STREAM_SIZE; i = i + 1) begin
        @(posedge clk);
        input_valid = 1'b1;
        input_data = input_stream_data[i];
        
        // 功能说明
        if (!input_ready) begin
            @(posedge input_ready);
        end
    end
    
    @(posedge clk);
    input_valid = 1'b0;

    // 功能说明
    if (DEBUG_PRINT) $display("DBG: conv1_buf0[0..3]=%0d,%0d,%0d,%0d time=%0t",
        $signed(u_cnn_top.u_conv1_layer.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[0]),
        $signed(u_cnn_top.u_conv1_layer.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[1]),
        $signed(u_cnn_top.u_conv1_layer.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[2]),
        $signed(u_cnn_top.u_conv1_layer.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[3]),
        $time);
    if (DEBUG_PRINT) $display("DBG: conv1_buffer_sel=%0d time=%0t", u_cnn_top.u_conv1_layer.ifmap_buffer_sel, $time);
    
    // 输出相关说明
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

    $display("LAYER_CYCLES sample=%0d conv1=%0d dw=%0d pw=%0d pool=%0d flatten=%0d fc=%0d sigmoid_out=%0d",
        sample_id,
        (t_conv1_s >= 0 && t_conv1_e >= 0) ? ((t_conv1_e - t_conv1_s) / CLK_PERIOD) : -1,
        (t_dw_s >= 0 && t_dw_e >= 0) ? ((t_dw_e - t_dw_s) / CLK_PERIOD) : -1,
        (t_pw_s >= 0 && t_pw_e >= 0) ? ((t_pw_e - t_pw_s) / CLK_PERIOD) : -1,
        (t_pool_s >= 0 && t_pool_e >= 0) ? ((t_pool_e - t_pool_s) / CLK_PERIOD) : -1,
        (t_flat_s >= 0 && t_flat_e >= 0) ? ((t_flat_e - t_flat_s) / CLK_PERIOD) : -1,
        (t_fc_s >= 0 && t_fc_e >= 0) ? ((t_fc_e - t_fc_s) / CLK_PERIOD) : -1,
        (t_sig_s >= 0 && t_sig_e >= 0) ? ((t_sig_e - t_sig_s) / CLK_PERIOD) : -1
    );

    dump_pipeline_data();
    
    // 输出相关说明
    if (output_data[15:0] <= 16'h7FFF && output_data[31:16] <= 16'h7FFF) begin
    end else begin
    end
    
    // 功能说明
    #2000;
    
    // 测试完成
    $finish;
end

// =============================================================================
// 监控与断言
// =============================================================================
always @(posedge clk) begin
    if (t_conv1_s < 0 && u_cnn_top.conv1_start) t_conv1_s <= $time;
    if (t_conv1_e < 0 && u_cnn_top.conv1_frame_done) t_conv1_e <= $time;
    if (t_dw_s < 0 && u_cnn_top.depthwise_start) t_dw_s <= $time;
    if (t_dw_e < 0 && u_cnn_top.depthwise_frame_done) t_dw_e <= $time;
    if (t_pw_s < 0 && u_cnn_top.pointwise_start) t_pw_s <= $time;
    if (t_pw_e < 0 && u_cnn_top.pointwise_frame_done) t_pw_e <= $time;
    if (t_pool_s < 0 && u_cnn_top.pool_out_wr_en) t_pool_s <= $time;
    if (t_pool_e < 0 && u_cnn_top.pool_done) t_pool_e <= $time;
    if (t_flat_s < 0 && u_cnn_top.fc_in_wr_en) t_flat_s <= $time;
    if (t_flat_e < 0 && u_cnn_top.pool_flatten_done) t_flat_e <= $time;
    if (t_fc_s < 0 && u_cnn_top.u_fc_layer.ctrl_batch_start) t_fc_s <= $time;
    if (t_fc_e < 0 && u_cnn_top.fc_frame_done) t_fc_e <= $time;
    if (t_sig_s < 0 && u_cnn_top.sigmoid_out_valid) t_sig_s <= $time;
    if (t_sig_e < 0 && output_valid) t_sig_e <= $time;

    if (output_valid) begin
        // 功能说明
        #0;
        if (DEBUG_PRINT) $display("INFO: output_valid asserted, raw_output=0x%08h time=%0t", output_data, $time);
    end

    if (u_cnn_top.u_fc_layer.pe_output_valid) begin
        pe_valid_count <= pe_valid_count + 1;
        #0;
        if (DEBUG_PRINT) $display("DBG: pe_output[%0d]=0x%02h time=%0t", pe_valid_count + 1, u_cnn_top.u_fc_layer.pe_output_data, $time);
    end

    if (u_cnn_top.u_fc_layer.out_valid) begin
        fc_valid_count <= fc_valid_count + 1;
        last_fc_word <= u_cnn_top.fc_out_data;
    end

    if (u_cnn_top.u_fc_layer.ctrl_batch_start) begin
        fc_batch_start_count <= fc_batch_start_count + 1;
    end

    if (u_cnn_top.u_fc_layer.ctrl_batch_done) begin
        fc_batch_done_count <= fc_batch_done_count + 1;
    end

    if (!x_seen_dw_to_pw && u_cnn_top.pointwise_ifmap_rd_en && (^u_cnn_top.pointwise_ifmap_data === 1'bx)) begin
        x_seen_dw_to_pw <= 1;
        if (DEBUG_PRINT) $display("XTRACE: first X at depthwise->pointwise path time=%0t", $time);
    end

    if (!x_seen_conv1_to_dw && u_cnn_top.depthwise_ifmap_rd_en && (^u_cnn_top.depthwise_ifmap_data === 1'bx)) begin
        x_seen_conv1_to_dw <= 1;
        if (DEBUG_PRINT) $display("XTRACE: first X at conv1->depthwise path time=%0t", $time);
    end

    if (!x_seen_pw_to_flatten && u_cnn_top.pool_flatten_en && (^u_cnn_top.pool_flatten_data === 1'bx)) begin
        x_seen_pw_to_flatten <= 1;
        if (DEBUG_PRINT) $display("XTRACE: first X at pointwise->flatten path time=%0t", $time);
    end

    if (!x_seen_pw_inbuf && u_cnn_top.u_pointwise_layer.input_buffer_rd_en && (^u_cnn_top.u_pointwise_layer.input_buffer_rd_data_bus === 1'bx)) begin
        x_seen_pw_inbuf <= 1;
        if (DEBUG_PRINT) $display("XTRACE: first X at pointwise input_buffer_rd_data_bus time=%0t", $time);
    end

    if (!x_seen_pw_pe && (^u_cnn_top.u_pointwise_layer.pe_output_data_bus === 1'bx)) begin
        x_seen_pw_pe <= 1;
        if (DEBUG_PRINT) $display("XTRACE: first X at pointwise pe_output_data_bus time=%0t", $time);
    end

    if (!x_seen_flatten_out && u_cnn_top.fc_in_wr_en && (^u_cnn_top.fc_in_data === 1'bx)) begin
        x_seen_flatten_out <= 1;
        if (DEBUG_PRINT) $display("XTRACE: first X at flatten->fc path time=%0t", $time);
    end

    if (!x_seen_fc_in && u_cnn_top.u_fc_layer.fc_input_rd_en && (^u_cnn_top.u_fc_layer.fc_input_rd_data === 1'bx)) begin
        x_seen_fc_in <= 1;
        if (DEBUG_PRINT) $display("XTRACE: first X at fc_input_rd_data time=%0t", $time);
    end

    if (u_cnn_top.fc_in_wr_en && fc_in_print_count < 8) begin
        fc_in_print_count <= fc_in_print_count + 1;
        if (DEBUG_PRINT) $display("DBG: fc_in[%0d]=0x%02h time=%0t", fc_in_print_count, u_cnn_top.fc_in_data, $time);
    end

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
        if (DEBUG_PRINT) $display("DBG: conv1_out ch1[0..3]=%0d,%0d,%0d,%0d time=%0t",
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[80]),
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[81]),
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[82]),
            $signed(u_cnn_top.u_conv1_layer.u_output_buffer.sram_mem[83]),
            $time);
    end

    if (u_cnn_top.depthwise_frame_done && dw_out_print_count == 0) begin
        dw_out_print_count <= 1;
        if (DEBUG_PRINT) $display("DBG: dw_out ch0[0..7]=%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d time=%0t",
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[0]),
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[1]),
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[2]),
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[3]),
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[4]),
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[5]),
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[6]),
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[7]),
            $time);
        if (DEBUG_PRINT) $display("DBG: dw_out ch1[0..3]=%0d,%0d,%0d,%0d time=%0t",
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[36]),
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[37]),
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[38]),
            $signed(u_cnn_top.u_depthwise_layer.u_output_buffer.sram_mem[39]),
            $time);
    end

    if (u_cnn_top.u_pointwise_layer.pw_out_wr_en && pw_wr_print_count < 160) begin
        pw_wr_print_count <= pw_wr_print_count + 1;
        if (DEBUG_PRINT) $display("DBG: pw_wr[%0d] ch=%0d point=%0d addr=%0d data=%0d time=%0t",
            pw_wr_print_count,
            u_cnn_top.u_pointwise_layer.ctrl_channel_idx,
            u_cnn_top.u_pointwise_layer.ctrl_output_point_idx,
            u_cnn_top.u_pointwise_layer.pw_out_wr_addr,
            $signed(u_cnn_top.u_pointwise_layer.pw_out_wr_data),
            $time);
    end

    if (u_cnn_top.u_pointwise_layer.ctrl_batch_start && pw_bs_print_count < 80) begin
        pw_bs_print_count <= pw_bs_print_count + 1;
        if (DEBUG_PRINT) $display("DBG: pw_bs[%0d] ch=%0d point=%0d kn=%0d time=%0t",
            pw_bs_print_count,
            u_cnn_top.u_pointwise_layer.ctrl_channel_idx,
            u_cnn_top.u_pointwise_layer.ctrl_output_point_idx,
            u_cnn_top.u_pointwise_layer.ctrl_global_kn,
            $time);
    end

    if (u_cnn_top.u_pointwise_layer.u_ctrl_unit.state == 3'b100) begin
        pw_wait_stall_count <= pw_wait_stall_count + 1;
        if (pw_wait_stall_count == 1000) begin
            if (DEBUG_PRINT) $display("DBG: pw_wait_stall ch=%0d point=%0d time=%0t",
                u_cnn_top.u_pointwise_layer.ctrl_channel_idx,
                u_cnn_top.u_pointwise_layer.ctrl_output_point_idx,
                $time);
        end
    end else begin
        pw_wait_stall_count <= 0;
    end

    if ((|u_cnn_top.u_pointwise_layer.pe_output_valid_bus) && pw_pe_group_print_count < 200) begin
        pw_pe_group_print_count <= pw_pe_group_print_count + 1;
        if (DEBUG_PRINT) $display("DBG: pw_pe[%0d] g0v=%0d g0d=%0d g1v=%0d g1d=%0d time=%0t",
            pw_pe_group_print_count,
            u_cnn_top.u_pointwise_layer.pe_output_valid_bus[0],
            $signed(u_cnn_top.u_pointwise_layer.pe_output_data_bus[7:0]),
            u_cnn_top.u_pointwise_layer.pe_output_valid_bus[32],
            $signed(u_cnn_top.u_pointwise_layer.pe_output_data_bus[32*8+7:32*8]),
            $time);
    end

    if (u_cnn_top.u_pointwise_layer.input_buffer_rd_en && pw_in_print_count < 8) begin
        pw_in_print_count <= pw_in_print_count + 1;
        if (DEBUG_PRINT) $display("DBG: pw_in[%0d] addr=%0d g0_0=%0d g0_1=%0d g1_0=%0d g1_1=%0d w0=%0d w32=%0d time=%0t",
            pw_in_print_count,
            u_cnn_top.u_pointwise_layer.ctrl_output_point_idx,
            $signed(u_cnn_top.u_pointwise_layer.input_buffer_rd_data_bus[7:0]),
            $signed(u_cnn_top.u_pointwise_layer.input_buffer_rd_data_bus[15:8]),
            $signed(u_cnn_top.u_pointwise_layer.input_buffer_rd_data_bus[256+7:256]),
            $signed(u_cnn_top.u_pointwise_layer.input_buffer_rd_data_bus[256+15:256+8]),
            $signed(u_cnn_top.u_pointwise_layer.weight_rd_data_bus[7:0]),
            $signed(u_cnn_top.u_pointwise_layer.weight_rd_data_bus[32*8+7:32*8]),
            $time);
    end

    if (u_cnn_top.u_conv1_layer.ctrl_mac_step && conv1_mac_print_count < 10) begin
        conv1_mac_print_count <= conv1_mac_print_count + 1;
        if (DEBUG_PRINT) $display("DBG: conv1_mac[%0d] sel=%0d addr0=%0d data0=%0d w0=%0d kn=%0d time=%0t",
            conv1_mac_print_count,
            u_cnn_top.u_conv1_layer.ifmap_buffer_sel,
            u_cnn_top.u_conv1_layer.ifmap_rd_addr[0],
            $signed(u_cnn_top.u_conv1_layer.ifmap_rd_data[0]),
            $signed(u_cnn_top.u_conv1_layer.weight_rd_data[0]),
            u_cnn_top.u_conv1_layer.ctrl_global_kn,
            $time);
    end

    if (u_cnn_top.u_fc_layer.pe_output_valid && fc_pe_print_count < 8) begin
        fc_pe_print_count <= fc_pe_print_count + 1;
        if (DEBUG_PRINT) $display("DBG: fc_pe_out[%0d] data=0x%02h time=%0t",
            fc_pe_print_count,
            u_cnn_top.u_fc_layer.pe_output_data,
            $time);
    end

    if (u_cnn_top.pointwise_frame_done && pw_out_print_count == 0) begin
        pw_out_print_count <= 1;
        if (DEBUG_PRINT) $display("DBG: pw_out ch0[0..7]=%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d time=%0t",
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[0]),
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[1]),
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[2]),
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[3]),
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[4]),
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[5]),
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[6]),
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[7]),
            $time);
        if (DEBUG_PRINT) $display("DBG: pw_out ch1[0..3]=%0d,%0d,%0d,%0d time=%0t",
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[36]),
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[37]),
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[38]),
            $signed(u_cnn_top.u_pointwise_layer.u_output_buffer.sram_mem[39]),
            $time);
    end

    if (u_cnn_top.sigmoid_out_valid && sigmoid_print_count < 4) begin
        sigmoid_print_count <= sigmoid_print_count + 1;
        last_sigmoid_word <= u_cnn_top.sigmoid_out_data;
        if (DEBUG_PRINT) $display("DBG: sigmoid_out[%0d]=0x%08h time=%0t",
            sigmoid_print_count,
            u_cnn_top.sigmoid_out_data,
            $time);
    end

    if ((|u_cnn_top.u_conv1_layer.pe_output_valid_bus) && conv1_pe_print_count < 6) begin
        conv1_pe_print_count <= conv1_pe_print_count + 1;
        if (DEBUG_PRINT) $display("DBG: conv1_pe_out[%0d] v0=%0d d0=%0d v8=%0d d8=%0d v16=%0d d16=%0d v24=%0d d24=%0d time=%0t",
            conv1_pe_print_count,
            u_cnn_top.u_conv1_layer.pe_output_valid_bus[0],
            $signed(u_cnn_top.u_conv1_layer.pe_output_data_bus[7:0]),
            u_cnn_top.u_conv1_layer.pe_output_valid_bus[8],
            $signed(u_cnn_top.u_conv1_layer.pe_output_data_bus[8*8+7:8*8]),
            u_cnn_top.u_conv1_layer.pe_output_valid_bus[16],
            $signed(u_cnn_top.u_conv1_layer.pe_output_data_bus[16*8+7:16*8]),
            u_cnn_top.u_conv1_layer.pe_output_valid_bus[24],
            $signed(u_cnn_top.u_conv1_layer.pe_output_data_bus[24*8+7:24*8]),
            $time);
    end
end

// =============================================================================
// 看门狗计时器
// =============================================================================
initial begin
    #SIM_TIMEOUT_NS;
    if (!output_seen) begin
        $display("RESULT sample=%0d timeout=1 in=%0s exp=%0s pass=0 pe_valid=%0d fc_valid=%0d fc_bs=%0d fc_bd=%0d", sample_id, input_file_path, expected_file_path, pe_valid_count, fc_valid_count, fc_batch_start_count, fc_batch_done_count);
    end
    $finish;
end

// =============================================================================
// 功能说明
// =============================================================================
initial begin
end

// =============================================================================
// 调试说明
// =============================================================================
// synthesis translate_off
integer frame_count;
initial frame_count = 0;

always @(posedge output_valid) begin
    frame_count <= frame_count + 1;
end
// synthesis translate_on

endmodule
