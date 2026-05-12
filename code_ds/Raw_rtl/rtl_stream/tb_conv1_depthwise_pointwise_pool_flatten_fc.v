`timescale 1ns/1ps

`include "rtl/conv1/conv1_layer.v"
`include "rtl/depthwise/depthwise_layer.v"
`include "rtl/pointwise/pointwise_layer.v"
`include "rtl/pooling/pooling.v"
`include "rtl/flatten/flatten.v"
`include "rtl/fc/fc_layer.v"
`include "rtl/sigmoid/sigmoid.v"

// =============================================================================
// 无全局控制直连验证 TB
// 链路：Conv1 -> Depthwise -> Pointwise -> Pooling -> Flatten -> FC -> Sigmoid
// 目标：验证纯数据链路正确性，并支持逐层 dump 与参考比对
// =============================================================================
module tb_conv1_depthwise_pointwise_pool_flatten_fc;
    localparam integer SOURCE_ROWS = 30;
    localparam integer SOURCE_COLS = 10;
    localparam integer SOURCE_SIZE = SOURCE_ROWS * SOURCE_COLS;

    localparam integer WINDOW_ROWS = 20;
    localparam integer WINDOW_COLS = 7;
    localparam integer WINDOW_COUNT = 8;
    localparam integer INPUT_LOAD_COUNT = WINDOW_ROWS * WINDOW_COLS;
    localparam integer PW_STREAM_TOTAL = 1152;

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

    // Pooling / Flatten / FC
    wire [7:0] pool_in_data;
    wire      pool_in_valid;
    wire [10:0] pool_in_addr;
    wire [7:0] pool_out_data;
    wire      pool_out_wr_en;
    wire [8:0] pool_out_addr;
    wire      pool_done;

    wire [10:0] flatten_in_addr;
    wire [7:0]  flatten_out_data;
    wire        flatten_out_wr_en;
    wire [8:0]  flatten_out_addr;
    wire        flatten_done;

    wire [7:0]  fc_ifmap_data;
    wire        fc_ifmap_wr_en;
    wire [8:0]  fc_ifmap_addr;
    wire [15:0] fc_out_data;
    wire        fc_out_valid;
    wire        fc_busy;
    wire        fc_frame_done;
    wire [31:0] sigmoid_out_data;
    wire        sigmoid_out_valid;

    // Input preload memories
    reg signed [7:0] source_mem [0:SOURCE_SIZE-1];
    reg signed [7:0] selected_mem [0:WINDOW_COUNT-1][0:INPUT_LOAD_COUNT-1];

    integer input_fd;
    integer exp_fd;
    integer i;
    integer row;
    integer col;
    integer window_idx;
    integer row_base;
    integer col_base;
    integer src_idx;
    integer tmp;
    integer scan_ret;
    integer plusarg_ret;
    integer sample_id;
    integer mismatch_count;
    integer compare_count;
    integer fc_in_count;
    integer pw_stream_count;
    integer expected_flatten_count;
    integer x_seen_conv1_to_dw;
    integer x_seen_dw_to_pw;
    integer x_seen_pw_to_pool;
    integer x_seen_pool_to_flatten;
    integer x_seen_flatten_to_fc;
    integer x_seen_fc_out;
    real expected0;
    real expected1;
    real dut0;
    real dut1;
    real err0;
    real err1;
    real abs_tol;
    integer pass;
    integer fc_out_count;
    integer k;
    reg signed [31:0] ref_acc0;
    reg signed [31:0] ref_acc1;
    reg signed [31:0] ref_bias0;
    reg signed [31:0] ref_bias1;
    reg signed [47:0] ref_prod0;
    reg signed [47:0] ref_prod1;
    reg signed [31:0] ref_q0;
    reg signed [31:0] ref_q1;
    integer ref_out0;
    integer ref_out1;
    integer pe_mac_dbg_count;
    integer pe_post_dbg_count;
    integer dump_fd;
    reg [1023:0] input_file_path;
    reg [1023:0] expected_file_path;
    reg pool_stream_en;
    reg [15:0] last_fc_word;
    reg [31:0] last_sigmoid_word;
    real dump_sig0;
    real dump_sig1;

    task dump_pipeline_data;
    begin
        // 逐层导出中间结果，供 scripts/compare_no_global_dump.py 对齐分析
        dump_fd = $fopen("sim_ng_conv1.txt", "w");
        if (dump_fd != 0) begin
            for (i = 0; i < 2560; i = i + 1) begin
                $fwrite(dump_fd, "%0d\n", $signed(u_conv1.u_output_buffer.sram_mem[i]));
            end
            $fclose(dump_fd);
        end

        dump_fd = $fopen("sim_ng_dw.txt", "w");
        if (dump_fd != 0) begin
            for (i = 0; i < 1152; i = i + 1) begin
                $fwrite(dump_fd, "%0d\n", $signed(u_depthwise.u_output_buffer.sram_mem[i]));
            end
            $fclose(dump_fd);
        end

        dump_fd = $fopen("sim_ng_pw.txt", "w");
        if (dump_fd != 0) begin
            for (i = 0; i < 1152; i = i + 1) begin
                $fwrite(dump_fd, "%0d\n", $signed(u_pointwise.u_output_buffer.sram_mem[i]));
            end
            $fclose(dump_fd);
        end

        dump_fd = $fopen("sim_ng_flat.txt", "w");
        if (dump_fd != 0) begin
            for (i = 0; i < 288; i = i + 1) begin
                $fwrite(dump_fd, "%0d\n", $signed(u_fc_layer.u_input_buffer.buffer0[i]));
            end
            $fclose(dump_fd);
        end

        dump_fd = $fopen("sim_ng_fc.txt", "w");
        if (dump_fd != 0) begin
            $fwrite(dump_fd, "%0d %0d\n", $signed(last_fc_word[7:0]), $signed(last_fc_word[15:8]));
            $fclose(dump_fd);
        end

        dump_fd = $fopen("sim_ng_sig.txt", "w");
        if (dump_fd != 0) begin
            $fwrite(dump_fd, "%0.6f %0.6f\n", dump_sig0, dump_sig1);
            $fclose(dump_fd);
        end
    end
    endtask

    // Conv1 -> Depthwise 直连
    assign conv1_out_rd_en = dw_ifmap_rd_en;
    assign conv1_out_rd_addr = dw_ifmap_addr;

    // Depthwise -> Pointwise 直连
    assign dw_out_rd_en = pw_ifmap_rd_en;
    assign dw_out_rd_addr = pw_ifmap_addr;

    // Pointwise 顺序流输入 Pooling
    assign pw_out_rd_en = pool_stream_en;
    assign pw_out_rd_addr = pw_stream_count[10:0];
    assign pool_in_data = pw_out_rd_data;
    assign pool_in_valid = pool_stream_en;
    assign pool_in_addr = pw_out_rd_addr;

    // Pooling -> Flatten -> FC 直连
    assign fc_ifmap_data = flatten_out_data;
    assign fc_ifmap_wr_en = flatten_out_wr_en;
    assign fc_ifmap_addr = flatten_out_addr;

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

    pooling u_pooling (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_data  (pool_in_data),
        .in_valid (pool_in_valid),
        .in_addr  (pool_in_addr),
        .out_data (pool_out_data),
        .out_wr_en(pool_out_wr_en),
        .out_addr (pool_out_addr),
        .done     (pool_done)
    );

    flatten u_flatten (
        .clk        (clk),
        .rst_n      (rst_n),
        .in_data    (pool_out_data),
        .in_valid   (pool_out_wr_en),
        .in_addr    (flatten_in_addr),
        .out_data   (flatten_out_data),
        .out_wr_en  (flatten_out_wr_en),
        .out_addr   (flatten_out_addr),
        .done       (flatten_done)
    );

    fc_layer u_fc_layer (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (flatten_done),
        .ifmap_data (fc_ifmap_data),
        .ifmap_wr_en(fc_ifmap_wr_en),
        .ifmap_addr (fc_ifmap_addr),
        .quant_n    (5'd15),
        .quant_m0   (16'd11),
        .out_data   (fc_out_data),
        .out_valid  (fc_out_valid),
        .busy       (fc_busy),
        .frame_done (fc_frame_done)
    );

    sigmoid u_sigmoid (
        .clk        (clk),
        .rst_n      (rst_n),
        .in_data    (fc_out_data),
        .in_valid   (fc_out_valid),
        .out_data   (sigmoid_out_data),
        .out_valid  (sigmoid_out_valid)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task load_input_and_select_windows;
    begin
        input_fd = $fopen(input_file_path, "r");
        if (input_fd == 0) begin
            $display("ERROR: cannot open input file: %0s", input_file_path);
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

    task load_expected_output;
    begin
        exp_fd = $fopen(expected_file_path, "r");
        if (exp_fd == 0) begin
            $display("ERROR: cannot open expected file: %0s", expected_file_path);
            $finish;
        end
        scan_ret = $fscanf(exp_fd, "%f %f", expected0, expected1);
        if (scan_ret != 2) begin
            $display("ERROR: failed to parse expected file: %0s", expected_file_path);
            $finish;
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

        pool_stream_en = 1'b0;
        pw_stream_count = 0;
        sample_id = 0;
        mismatch_count = 0;
        compare_count = 0;
        fc_in_count = 0;
        expected_flatten_count = 0;
        x_seen_conv1_to_dw = 0;
        x_seen_dw_to_pw = 0;
        x_seen_pw_to_pool = 0;
        x_seen_pool_to_flatten = 0;
        x_seen_flatten_to_fc = 0;
        x_seen_fc_out = 0;
        abs_tol = 0.15;
        fc_out_count = 0;
        pe_mac_dbg_count = 0;
        pe_post_dbg_count = 0;
        dut0 = 0;
        dut1 = 0;
        last_fc_word = 16'b0;
        last_sigmoid_word = 32'b0;
        input_file_path = "CNN_test_data/In/0.txt";
        expected_file_path = "CNN_test_data/Out/0.txt";

        plusarg_ret = $value$plusargs("IN_FILE=%s", input_file_path);
        plusarg_ret = $value$plusargs("EXP_FILE=%s", expected_file_path);

        load_input_and_select_windows();
        load_expected_output();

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

        pool_stream_en = 1'b1;
        for (pw_stream_count = 0; pw_stream_count < PW_STREAM_TOTAL; pw_stream_count = pw_stream_count + 1) begin
            @(posedge clk);
        end
        pool_stream_en = 1'b0;
        wait (pool_done == 1'b1);
        @(posedge clk);

        wait (fc_frame_done == 1'b1);
        @(posedge clk);

        ref_acc0 = 0;
        ref_acc1 = 0;
        for (k = 0; k < 288; k = k + 1) begin
            ref_acc0 = ref_acc0 +
                $signed(u_fc_layer.u_input_buffer.buffer0[k]) *
                $signed(u_fc_layer.u_weight_rom.weight_rom[k]);
            ref_acc1 = ref_acc1 +
                $signed(u_fc_layer.u_input_buffer.buffer0[k]) *
                $signed(u_fc_layer.u_weight_rom.weight_rom[k + 288]);
        end
        ref_bias0 = $signed(ref_acc0) + $signed(u_fc_layer.u_bias_memory.bias_mem[0]);
        ref_bias1 = $signed(ref_acc1) + $signed(u_fc_layer.u_bias_memory.bias_mem[1]);
        ref_prod0 = $signed(ref_bias0) * $signed(16'd11);
        ref_prod1 = $signed(ref_bias1) * $signed(16'd11);
        ref_q0 = ref_prod0 >>> 15;
        ref_q1 = ref_prod1 >>> 15;
        if (ref_q0 > 127) ref_out0 = 127;
        else if (ref_q0 < -128) ref_out0 = -128;
        else ref_out0 = ref_q0;
        if (ref_q1 > 127) ref_out1 = 127;
        else if (ref_q1 < -128) ref_out1 = -128;
        else ref_out1 = ref_q1;
        $display("DBG_FC_REF: acc0=%0d acc1=%0d bias0=%0d bias1=%0d q0=%0d q1=%0d out0=%0d out1=%0d",
            ref_acc0, ref_acc1, ref_bias0, ref_bias1, ref_q0, ref_q1, ref_out0, ref_out1);

        wait (sigmoid_out_valid == 1'b1);
        dut0 = $itor($signed(sigmoid_out_data[15:0])) / 32768.0;
        dut1 = $itor($signed(sigmoid_out_data[31:16])) / 32768.0;
        dump_sig0 = dut0;
        dump_sig1 = dut1;
        last_sigmoid_word = sigmoid_out_data;
        err0 = (dut0 >= expected0) ? (dut0 - expected0) : (expected0 - dut0);
        err1 = (dut1 >= expected1) ? (dut1 - expected1) : (expected1 - dut1);
        pass = (err0 <= abs_tol && err1 <= abs_tol) ? 1 : 0;

        $display("RESULT_SIG sample=%0d in=%0s exp=%0s dut0=%0.6f dut1=%0.6f exp0=%0.6f exp1=%0.6f err0=%0.6f err1=%0.6f tol=%0.6f pass=%0d",
            sample_id, input_file_path, expected_file_path,
            dut0, dut1, expected0, expected1, err0, err1, abs_tol, pass);

        dump_pipeline_data();

        #2000;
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
        if (!x_seen_pw_to_pool && pool_stream_en && (^pw_out_rd_data === 1'bx)) begin
            x_seen_pw_to_pool <= 1;
            $display("XTRACE: first X at pointwise->pool path time=%0t", $time);
        end
        if (!x_seen_pool_to_flatten && pool_out_wr_en && (^pool_out_data === 1'bx)) begin
            x_seen_pool_to_flatten <= 1;
            $display("XTRACE: first X at pool->flatten path time=%0t", $time);
        end
        if (!x_seen_flatten_to_fc && fc_ifmap_wr_en && (^fc_ifmap_data === 1'bx)) begin
            x_seen_flatten_to_fc <= 1;
            $display("XTRACE: first X at flatten->fc path time=%0t", $time);
        end
        if (!x_seen_fc_out && fc_out_valid && (^fc_out_data === 1'bx)) begin
            x_seen_fc_out <= 1;
            $display("XTRACE: first X at fc output path time=%0t", $time);
        end

        if (fc_ifmap_wr_en && fc_in_count < 12) begin
            fc_in_count <= fc_in_count + 1;
            $display("DBG_FC_IN[%0d]: addr=%0d data=%0d time=%0t",
                fc_in_count, fc_ifmap_addr, $signed(fc_ifmap_data), $time);
        end

        if (pool_out_wr_en && expected_flatten_count < 12) begin
            expected_flatten_count <= expected_flatten_count + 1;
            $display("DBG_POOL_OUT[%0d]: addr=%0d data=%0d time=%0t",
                expected_flatten_count, pool_out_addr, $signed(pool_out_data), $time);
        end

        if (fc_out_valid) begin
            fc_out_count <= fc_out_count + 1;
            last_fc_word <= fc_out_data;
            $display("DBG_FC_OUT[%0d]: raw=0x%04h lo=%0d hi=%0d time=%0t",
                fc_out_count, fc_out_data, $signed(fc_out_data[7:0]), $signed(fc_out_data[15:8]), $time);
        end

        if (sigmoid_out_valid) begin
            last_sigmoid_word <= sigmoid_out_data;
            $display("DBG_SIG_OUT: raw=0x%08h lo=%0.6f hi=%0.6f time=%0t",
                sigmoid_out_data,
                $itor($signed(sigmoid_out_data[15:0])) / 32768.0,
                $itor($signed(sigmoid_out_data[31:16])) / 32768.0,
                $time);
        end

        if (u_fc_layer.ctrl_mac_step && pe_mac_dbg_count < 12) begin
            pe_mac_dbg_count <= pe_mac_dbg_count + 1;
            $display("DBG_FC_MAC[%0d]: out_idx=%0d kn=%0d ifmap_addr=%0d ifmap=%0d weight_addr=%0d weight=%0d mul=%0d acc=%0d",
                pe_mac_dbg_count,
                u_fc_layer.ctrl_output_idx,
                u_fc_layer.ctrl_global_kn,
                u_fc_layer.fc_input_rd_addr,
                $signed(u_fc_layer.fc_input_rd_data),
                u_fc_layer.fc_weight_rd_addr,
                $signed(u_fc_layer.fc_weight_rd_data),
                $signed(u_fc_layer.u_fc_pe_core.mul_result),
                $signed(u_fc_layer.u_fc_pe_core.accumulator));
        end

        if (u_fc_layer.u_fc_pe_core.state == 2'b10 && pe_post_dbg_count < 4) begin
            pe_post_dbg_count <= pe_post_dbg_count + 1;
            $display("DBG_FC_POST[%0d]: out_idx=%0d mac_cnt=%0d acc=%0d bias=%0d qn=%0d qm0=%0d",
                pe_post_dbg_count,
                u_fc_layer.ctrl_output_idx,
                u_fc_layer.u_fc_pe_core.mac_counter,
                $signed(u_fc_layer.u_fc_pe_core.accumulator),
                $signed(u_fc_layer.fc_bias_rd_data),
                u_fc_layer.u_fc_pe_core.quant_n,
                $signed(u_fc_layer.u_fc_pe_core.quant_m0));
        end
    end
endmodule
