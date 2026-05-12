`timescale 1ns/1ps

`include "rtl/conv1/conv1_layer.v"
`include "rtl/depthwise/depthwise_layer.v"

module tb_conv1_depthwise;
    localparam EXPECT_DW_RELU = 1;

    localparam integer SOURCE_ROWS = 30;
    localparam integer SOURCE_COLS = 10;
    localparam integer SOURCE_SIZE = SOURCE_ROWS * SOURCE_COLS;

    localparam integer WINDOW_ROWS = 20;
    localparam integer WINDOW_COLS = 7;
    localparam integer WINDOW_COUNT = 8;
    localparam integer INPUT_LOAD_COUNT = WINDOW_ROWS * WINDOW_COLS;

    localparam integer CONV1_OUT_CHANNELS = 32;
    localparam integer CONV1_POINTS_PER_CH = 80;

    localparam integer DW_OUT_CHANNELS = 32;
    localparam integer DW_OUT_ROWS = 18;
    localparam integer DW_OUT_COLS = 2;
    localparam integer DW_POINTS_PER_CH = DW_OUT_ROWS * DW_OUT_COLS;
    localparam integer DW_TOTAL_POINTS = DW_OUT_CHANNELS * DW_POINTS_PER_CH;

    localparam integer DW_WEIGHT_COUNT = 288;
    localparam integer DW_BIAS_COUNT = 32;

    reg clk;
    reg rst_n;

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

    reg dw_start;
    reg [4:0] dw_quant_n;
    reg [15:0] dw_quant_m0;
    reg dw_out_rd_en;
    reg [10:0] dw_out_rd_addr;
    wire [7:0] dw_out_rd_data;
    wire dw_busy;
    wire dw_frame_done;

    wire dw_ifmap_rd_en;
    wire [12:0] dw_ifmap_addr;

    reg signed [7:0] source_mem [0:SOURCE_SIZE-1];
    reg signed [7:0] selected_mem [0:WINDOW_COUNT-1][0:INPUT_LOAD_COUNT-1];

    reg signed [7:0] dw_weight_flat [0:DW_WEIGHT_COUNT-1];
    reg signed [15:0] dw_bias_flat [0:DW_BIAS_COUNT-1];

    integer input_fd;
    integer w_fd;
    integer b_fd;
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

    integer mismatch_count;
    integer compare_count;
    integer expected0;
    integer expected1;
    integer actual0;
    integer actual1;
    integer dbg_mac_count;

    // Conv1 -> Depthwise direct connection
    assign conv1_out_rd_en = dw_ifmap_rd_en;
    assign conv1_out_rd_addr = dw_ifmap_addr;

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

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // 调试打印：仅跟踪 DW 的第一个输出点(ch=0, point=0)在 9 次 MAC 过程中的关键量。
    // 分开打印四个信号，方便逐个确认相位是否对齐。
    always @(posedge clk) begin
        if (rst_n && dw_busy) begin
            if (u_depthwise.u_ctrl_unit.state == 3'b010 &&
                u_depthwise.u_ctrl_unit.point_counter == 6'd0 &&
                u_depthwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.state == 2'b01) begin
                dbg_mac_count = u_depthwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.mac_counter;
                if (dbg_mac_count < 9) begin
                    $display("DBG_DW_KN: kn=%0d tap=%0d",
                        u_depthwise.ctrl_global_kn,
                        dbg_mac_count);
                    $display("DBG_DW_RD_ADDR: rd_addr=%0d", dw_ifmap_addr);
                    $display("DBG_DW_IFMAP0: ifmap0=%0d", 
                        $signed(conv1_out_rd_data[7:0]));
                    $display("DBG_DW_W0: w0=%0d",
                        $signed(u_depthwise.weight_rd_data_bus[7:0]));
                    $display("DBG_DW_ACC: acc=%0d",
                        $signed(u_depthwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.accumulator));
                end
            end

            if (u_depthwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.output_valid) begin
                if (u_depthwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.output_point_idx_aligned == 6'd0) begin
                    $display("DBG_DW_OUT0: acc=%0d bias=%0d qshift=%0d out=%0d",
                        $signed(u_depthwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.accumulator),
                        $signed(u_depthwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.bias_extended),
                        $signed(u_depthwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.quant_shifted),
                        $signed(u_depthwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.output_data));
                end
            end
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

    task load_depthwise_params;
    begin
        w_fd = $fopen("CNN_test_data/Param/Param_DWConv_Weight.txt", "r");
        if (w_fd == 0) begin
            $display("ERROR: cannot open CNN_test_data/Param/Param_DWConv_Weight.txt");
            $finish;
        end
        for (i = 0; i < DW_WEIGHT_COUNT; i = i + 1) begin
            scan_ret = $fscanf(w_fd, "%d", tmp);
            if (scan_ret != 1) begin
                $display("ERROR: Param_DWConv_Weight.txt parse failed at index %0d", i);
                $finish;
            end
            dw_weight_flat[i] = tmp[7:0];
        end
        $fclose(w_fd);

        b_fd = $fopen("CNN_test_data/Param/Param_DWConv_Bias.txt", "r");
        if (b_fd == 0) begin
            $display("ERROR: cannot open CNN_test_data/Param/Param_DWConv_Bias.txt");
            $finish;
        end
        for (i = 0; i < DW_BIAS_COUNT; i = i + 1) begin
            scan_ret = $fscanf(b_fd, "%d", tmp);
            if (scan_ret != 1) begin
                $display("ERROR: Param_DWConv_Bias.txt parse failed at index %0d", i);
                $finish;
            end
            dw_bias_flat[i] = tmp[15:0];
        end
        $fclose(b_fd);

        // 第二层权重和偏置由 RTL 内部从 txt 参数文件自动加载。
        // 这里保留文件读取，只用于确认参数文件格式正确。
    end
    endtask

    task compare_depthwise_output;
    begin
        mismatch_count = 0;
        compare_count = 0;

        exp_fd = $fopen("CNN_test_data/Test/Out_DWConv.txt", "r");
        if (exp_fd == 0) begin
            $display("ERROR: cannot open CNN_test_data/Test/Out_DWConv.txt");
            $finish;
        end

        dw_out_rd_en = 1'b1;
        for (ch = 0; ch < DW_OUT_CHANNELS; ch = ch + 1) begin
            for (row = 0; row < DW_OUT_ROWS; row = row + 1) begin
                scan_ret = $fscanf(exp_fd, "%d %d", expected0, expected1);
                if (scan_ret != 2) begin
                    $display("ERROR: Out_DWConv.txt parse failed at ch=%0d row=%0d", ch, row);
                    $finish;
                end

                if (EXPECT_DW_RELU) begin
                    if (expected0 < 0) expected0 = 0;
                    if (expected1 < 0) expected1 = 0;
                end

                dw_out_rd_addr = ch * DW_POINTS_PER_CH + row * DW_OUT_COLS;
                #1;
                actual0 = $signed(dw_out_rd_data);
                compare_count = compare_count + 1;
                if (actual0 !== expected0) begin
                    mismatch_count = mismatch_count + 1;
                    if (mismatch_count <= 30) begin
                        $display("Mismatch0: ch=%0d row=%0d col=0 exp=%0d act=%0d", ch, row, expected0, actual0);
                    end
                end

                dw_out_rd_addr = ch * DW_POINTS_PER_CH + row * DW_OUT_COLS + 1;
                #1;
                actual1 = $signed(dw_out_rd_data);
                compare_count = compare_count + 1;
                if (actual1 !== expected1) begin
                    mismatch_count = mismatch_count + 1;
                    if (mismatch_count <= 30) begin
                        $display("Mismatch1: ch=%0d row=%0d col=1 exp=%0d act=%0d", ch, row, expected1, actual1);
                    end
                end

                @(posedge clk);
            end
        end
        dw_out_rd_en = 1'b0;
        dw_out_rd_addr = 11'd0;

        $fclose(exp_fd);

        if (mismatch_count == 0) begin
            $display("DW TB PASS: Conv1->Depthwise matched Out_DWConv (%0d values)", compare_count);
        end else begin
            $display("DW TB FAIL: mismatches=%0d/%0d", mismatch_count, compare_count);
        end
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
        dw_out_rd_en = 1'b0;
        dw_out_rd_addr = 11'd0;

        load_input_and_select_windows();

        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        preload_conv1_input_buffers();
        load_depthwise_params();

        // Run Conv1 first, then start DW using direct port connection.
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

        compare_depthwise_output();

        #100;
        $finish;
    end

endmodule
