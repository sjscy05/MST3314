`timescale 1ns/1ps

`include "rtl/conv1/conv1_layer.v"
`include "rtl/depthwise/depthwise_layer.v"
`include "rtl/pointwise/pointwise_layer.v"

module tb_conv1_depthwise_pointwise;
    localparam integer SOURCE_ROWS = 30;
    localparam integer SOURCE_COLS = 10;
    localparam integer SOURCE_SIZE = SOURCE_ROWS * SOURCE_COLS;

    localparam integer WINDOW_ROWS = 20;
    localparam integer WINDOW_COLS = 7;
    localparam integer WINDOW_COUNT = 8;
    localparam integer INPUT_LOAD_COUNT = WINDOW_ROWS * WINDOW_COLS;

    localparam integer PW_OUT_CHANNELS = 32;
    localparam integer PW_OUT_ROWS = 18;
    localparam integer PW_OUT_COLS = 2;
    localparam integer PW_POINTS_PER_CH = PW_OUT_ROWS * PW_OUT_COLS;
    localparam integer PW_TOTAL_POINTS = PW_OUT_CHANNELS * PW_POINTS_PER_CH;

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
    reg pw_out_rd_en;
    reg [10:0] pw_out_rd_addr;
    wire [7:0] pw_out_rd_data;
    wire pw_busy;
    wire pw_frame_done;

    // Input preload memories
    reg signed [7:0] source_mem [0:SOURCE_SIZE-1];
    reg signed [7:0] selected_mem [0:WINDOW_COUNT-1][0:INPUT_LOAD_COUNT-1];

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

    integer mismatch_count;
    integer compare_count;
    integer expected0;
    integer expected1;
    integer actual0;
    integer actual1;
    integer pw_dbg_mac_print_count;
    integer pw_dbg_pe_print_count;
    integer pw_dbg_wr_print_count;
    integer pw_dbg_buf_dump_count;
    integer pw_dbg_k;
    integer pw_dbg_abs_point;
    integer pw_dbg_local_point;
    integer pw_dbg_buf_addr;
    integer pw_dbg_src_addr;
    integer pw_dbg_cycle_print_count;

    // Conv1 -> DW direct connection
    assign conv1_out_rd_en = dw_ifmap_rd_en;
    assign conv1_out_rd_addr = dw_ifmap_addr;

    // DW -> PW direct connection
    assign dw_out_rd_en = pw_ifmap_rd_en;
    assign dw_out_rd_addr = pw_ifmap_addr;

    conv1_layer u_conv1 (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (conv1_start),
        .ifmap_data (conv1_ifmap_data),
        .ifmap_wr_en(conv1_ifmap_wr_en),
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

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // Pointwise 调试：聚焦 ch=0 且 point=0/1，逐拍观察读数、权重、累加和写回对齐。
    always @(posedge clk) begin
        if (rst_n && pw_busy) begin
            if (u_pointwise.u_ctrl_unit.state == 3'b011 &&
                u_pointwise.ctrl_channel_idx == 6'd0 &&
                (u_pointwise.ctrl_output_point_idx == 6'd0 || u_pointwise.ctrl_output_point_idx == 6'd1) &&
                pw_dbg_mac_print_count < 40) begin
                pw_dbg_mac_print_count = pw_dbg_mac_print_count + 1;
                $display("DBG_PW_MAC[%0d]: ch=%0d point=%0d kn=%0d ifmap_addr=%0d rd0=%0d rd1=%0d w0=%0d w32=%0d mc0=%0d if0=%0d mul0=%0d acc0=%0d acc32=%0d",
                    pw_dbg_mac_print_count,
                    u_pointwise.ctrl_channel_idx,
                    u_pointwise.ctrl_output_point_idx,
                    u_pointwise.ctrl_global_kn,
                    pw_ifmap_addr,
                    $signed(u_pointwise.input_buffer_rd_data_bus[7:0]),
                    $signed(u_pointwise.input_buffer_rd_data_bus[256+7:256]),
                    $signed(u_pointwise.weight_rd_data_bus[7:0]),
                    $signed(u_pointwise.weight_rd_data_bus[32*8+7:32*8]),
                        u_pointwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.mac_counter,
                        $signed(u_pointwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.current_ifmap),
                        $signed(u_pointwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.mul_result),
                    $signed(u_pointwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.accumulator),
                    $signed(u_pointwise.u_pe_array.PE_ARRAY_GEN[32].u_pe_core.accumulator));
            end

                    if (u_pointwise.u_ctrl_unit.state == 3'b011 &&
                    u_pointwise.ctrl_channel_idx == 6'd0 &&
                    u_pointwise.ctrl_output_point_idx == 6'd0 &&
                    pw_dbg_cycle_print_count < 8) begin
                    pw_dbg_cycle_print_count = pw_dbg_cycle_print_count + 1;
                    $display("DBG_PW_BUS[%0d]: kn=%0d step=%0d bus0=%0d,%0d,%0d,%0d mc0=%0d if0=%0d",
                        pw_dbg_cycle_print_count,
                        u_pointwise.ctrl_global_kn,
                        u_pointwise.ctrl_mac_step,
                        $signed(u_pointwise.input_buffer_rd_data_bus[7:0]),
                        $signed(u_pointwise.input_buffer_rd_data_bus[15:8]),
                        $signed(u_pointwise.input_buffer_rd_data_bus[23:16]),
                        $signed(u_pointwise.input_buffer_rd_data_bus[31:24]),
                        u_pointwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.mac_counter,
                        $signed(u_pointwise.u_pe_array.PE_ARRAY_GEN[0].u_pe_core.current_ifmap));
                    end

            if ((u_pointwise.pe_output_valid_bus[0] || u_pointwise.pe_output_valid_bus[32]) &&
                pw_dbg_pe_print_count < 20) begin
                pw_dbg_pe_print_count = pw_dbg_pe_print_count + 1;
                $display("DBG_PW_PE[%0d]: ch=%0d point=%0d v0=%0d d0=%0d v32=%0d d32=%0d",
                    pw_dbg_pe_print_count,
                    u_pointwise.ctrl_channel_idx,
                    u_pointwise.ctrl_output_point_idx,
                    u_pointwise.pe_output_valid_bus[0],
                    $signed(u_pointwise.pe_output_data_bus[7:0]),
                    u_pointwise.pe_output_valid_bus[32],
                    $signed(u_pointwise.pe_output_data_bus[32*8+7:32*8]));
            end

            if ((u_pointwise.pw_out_wr_en || u_pointwise.u_output_write_ctrl.pending_write) &&
                pw_dbg_wr_print_count < 40) begin
                pw_dbg_wr_print_count = pw_dbg_wr_print_count + 1;
                $display("DBG_PW_WR[%0d]: bs=%0d ch=%0d point=%0d pending=%0d sel_lane=%0d can=%0d wr_en=%0d wr_addr=%0d wr_data=%0d",
                    pw_dbg_wr_print_count,
                    u_pointwise.ctrl_batch_start,
                    u_pointwise.ctrl_channel_idx,
                    u_pointwise.ctrl_output_point_idx,
                    u_pointwise.u_output_write_ctrl.pending_write,
                    u_pointwise.u_output_write_ctrl.selected_lane,
                    u_pointwise.u_output_write_ctrl.can_write_now,
                    u_pointwise.pw_out_wr_en,
                    u_pointwise.pw_out_wr_addr,
                    $signed(u_pointwise.pw_out_wr_data));
            end

            if (u_pointwise.u_ctrl_unit.state == 3'b010 && pw_dbg_buf_dump_count < 2) begin
                pw_dbg_buf_dump_count = pw_dbg_buf_dump_count + 1;
                $display("DBG_PW_BUF[%0d]: g0[0..3]=%0d,%0d,%0d,%0d g1[0..3]=%0d,%0d,%0d,%0d",
                    pw_dbg_buf_dump_count,
                    $signed(u_pointwise.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[0]),
                    $signed(u_pointwise.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[1]),
                    $signed(u_pointwise.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[2]),
                    $signed(u_pointwise.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[3]),
                    $signed(u_pointwise.INPUT_BUFFER_GROUP_INST[1].u_input_buffer.buffer0[0]),
                    $signed(u_pointwise.INPUT_BUFFER_GROUP_INST[1].u_input_buffer.buffer0[1]),
                    $signed(u_pointwise.INPUT_BUFFER_GROUP_INST[1].u_input_buffer.buffer0[2]),
                    $signed(u_pointwise.INPUT_BUFFER_GROUP_INST[1].u_input_buffer.buffer0[3]));
            end

            if (u_pointwise.u_ctrl_unit.state == 3'b010 &&
                u_pointwise.ctrl_channel_idx == 6'd0 &&
                (u_pointwise.ctrl_output_point_idx == 6'd0 || u_pointwise.ctrl_output_point_idx == 6'd1) &&
                pw_dbg_buf_dump_count < 4) begin
                pw_dbg_buf_dump_count = pw_dbg_buf_dump_count + 1;
                pw_dbg_abs_point = u_pointwise.ctrl_output_point_idx;
                pw_dbg_local_point = pw_dbg_abs_point >> 1;
                $display("DBG_PW_MAP[%0d]: point=%0d group=%0d local=%0d",
                    pw_dbg_buf_dump_count,
                    pw_dbg_abs_point,
                    pw_dbg_abs_point[0],
                    pw_dbg_local_point);
                for (pw_dbg_k = 0; pw_dbg_k < 32; pw_dbg_k = pw_dbg_k + 1) begin
                    pw_dbg_buf_addr = pw_dbg_local_point * 32 + pw_dbg_k;
                    pw_dbg_src_addr = pw_dbg_k * 36 + pw_dbg_abs_point;
                    if (pw_dbg_abs_point[0] == 1'b0) begin
                        $display("  k=%0d buf_g0[%0d]=%0d dw[%0d]=%0d",
                            pw_dbg_k,
                            pw_dbg_buf_addr,
                            $signed(u_pointwise.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[pw_dbg_buf_addr]),
                            pw_dbg_src_addr,
                            $signed(u_depthwise.u_output_buffer.sram_mem[pw_dbg_src_addr]));
                    end else begin
                        $display("  k=%0d buf_g1[%0d]=%0d dw[%0d]=%0d",
                            pw_dbg_k,
                            pw_dbg_buf_addr,
                            $signed(u_pointwise.INPUT_BUFFER_GROUP_INST[1].u_input_buffer.buffer0[pw_dbg_buf_addr]),
                            pw_dbg_src_addr,
                            $signed(u_depthwise.u_output_buffer.sram_mem[pw_dbg_src_addr]));
                    end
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

    task compare_pointwise_output;
    begin
        mismatch_count = 0;
        compare_count = 0;

        exp_fd = $fopen("CNN_test_data/Test/Out_PWConv.txt", "r");
        if (exp_fd == 0) begin
            $display("ERROR: cannot open CNN_test_data/Test/Out_PWConv.txt");
            $finish;
        end

        pw_out_rd_en = 1'b1;
        for (ch = 0; ch < PW_OUT_CHANNELS; ch = ch + 1) begin
            for (row = 0; row < PW_OUT_ROWS; row = row + 1) begin
                scan_ret = $fscanf(exp_fd, "%d %d", expected0, expected1);
                if (scan_ret != 2) begin
                    $display("ERROR: Out_PWConv.txt parse failed at ch=%0d row=%0d", ch, row);
                    $finish;
                end

                pw_out_rd_addr = ch * PW_POINTS_PER_CH + row * PW_OUT_COLS;
                #1;
                actual0 = $signed(pw_out_rd_data);
                compare_count = compare_count + 1;
                if (actual0 !== expected0) begin
                    mismatch_count = mismatch_count + 1;
                    if (mismatch_count <= 30) begin
                        $display("PW Mismatch0: ch=%0d row=%0d col=0 exp=%0d act=%0d", ch, row, expected0, actual0);
                    end
                end

                pw_out_rd_addr = ch * PW_POINTS_PER_CH + row * PW_OUT_COLS + 1;
                #1;
                actual1 = $signed(pw_out_rd_data);
                compare_count = compare_count + 1;
                if (actual1 !== expected1) begin
                    mismatch_count = mismatch_count + 1;
                    if (mismatch_count <= 30) begin
                        $display("PW Mismatch1: ch=%0d row=%0d col=1 exp=%0d act=%0d", ch, row, expected1, actual1);
                    end
                end

                @(posedge clk);
            end
        end
        pw_out_rd_en = 1'b0;
        pw_out_rd_addr = 11'd0;

        $fclose(exp_fd);

        if (mismatch_count == 0) begin
            $display("3-LAYER TB PASS: Conv1->DW->PW matched Out_PWConv (%0d values)", compare_count);
        end else begin
            $display("3-LAYER TB FAIL: mismatches=%0d/%0d", mismatch_count, compare_count);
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

        pw_start = 1'b0;
        pw_quant_n = 5'd13;
        pw_quant_m0 = 16'd69;
        pw_out_rd_en = 1'b0;
        pw_out_rd_addr = 11'd0;
        pw_dbg_mac_print_count = 0;
        pw_dbg_pe_print_count = 0;
        pw_dbg_wr_print_count = 0;
        pw_dbg_buf_dump_count = 0;
        pw_dbg_cycle_print_count = 0;

        load_input_and_select_windows();

        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        preload_conv1_input_buffers();

        // Stage 1: Conv1
        conv1_start = 1'b1;
        @(posedge clk);
        conv1_start = 1'b0;
        wait (conv1_frame_done == 1'b1);
        @(posedge clk);

        // Stage 2: Depthwise
        dw_start = 1'b1;
        @(posedge clk);
        dw_start = 1'b0;
        wait (dw_frame_done == 1'b1);
        @(posedge clk);
        $display("DBG_DW_SRAM: ch0[0..7]=%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
            $signed(u_depthwise.u_output_buffer.sram_mem[0]),
            $signed(u_depthwise.u_output_buffer.sram_mem[1]),
            $signed(u_depthwise.u_output_buffer.sram_mem[2]),
            $signed(u_depthwise.u_output_buffer.sram_mem[3]),
            $signed(u_depthwise.u_output_buffer.sram_mem[4]),
            $signed(u_depthwise.u_output_buffer.sram_mem[5]),
            $signed(u_depthwise.u_output_buffer.sram_mem[6]),
            $signed(u_depthwise.u_output_buffer.sram_mem[7]));

        // Stage 3: Pointwise
        pw_start = 1'b1;
        @(posedge clk);
        pw_start = 1'b0;
        wait (pw_frame_done == 1'b1);
        @(posedge clk);

        compare_pointwise_output();

        #100;
        $finish;
    end
endmodule
