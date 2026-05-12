`timescale 1ns/1ps

`include "conv1_layer.v"

module tb_conv1_layer;
    reg         clk;
    reg         rst_n;
    reg         start;
    reg  [7:0]  ifmap_data;
    reg         ifmap_wr_en;
    reg  [8:0]  ifmap_addr;
    reg  [4:0]  quant_n;
    reg  [15:0] quant_m0;
    reg         out_rd_en;
    reg  [12:0] out_rd_addr;
    wire [255:0] out_rd_data;
    wire        busy;
    wire        frame_done;

    localparam integer SOURCE_ROWS = 30;
    localparam integer SOURCE_COLS = 10;
    localparam integer WINDOW_ROWS = 20;
    localparam integer WINDOW_COLS = 7;
    localparam integer WINDOW_COUNT = 8;
    localparam integer OUTPUT_CHANNELS  = 32;
    localparam integer OUTPUT_POINTS    = 80;
    localparam integer TOTAL_OUTPUTS    = OUTPUT_CHANNELS * OUTPUT_POINTS;
    localparam integer INPUT_LOAD_COUNT = WINDOW_ROWS * WINDOW_COLS;

    reg signed [7:0] source_mem [0:SOURCE_ROWS*SOURCE_COLS-1];
    reg signed [7:0] selected_mem [0:WINDOW_COUNT-1][0:INPUT_LOAD_COUNT-1];
    integer expected_mem [0:TOTAL_OUTPUTS-1];

    integer input_fd;
    integer output_fd;
    integer i;
    integer ch;
    integer point;
    integer tmp;
    integer actual;
    integer expected;
    integer mismatch_count;
    integer window_idx;
    integer row_base;
    integer col_base;
    integer row_idx;
    integer col_idx;
    integer source_idx;

    conv1_layer dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .ifmap_data (ifmap_data),
        .ifmap_wr_en(ifmap_wr_en),
        .ifmap_group_sel(3'd0),
        .ifmap_addr (ifmap_addr),
        .quant_n    (quant_n),
        .quant_m0   (quant_m0),
        .out_rd_en  (out_rd_en),
        .out_rd_addr(out_rd_addr),
        .out_rd_data(out_rd_data),
        .busy       (busy),
        .frame_done (frame_done)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        rst_n = 1'b0;
        start = 1'b0;
        ifmap_data = 8'd0;
        ifmap_wr_en = 1'b0;
        ifmap_addr = 9'd0;
        quant_n = 5'd14;
        quant_m0 = 16'd111;
        out_rd_en = 1'b0;
        out_rd_addr = 13'b0;
        mismatch_count = 0;

        for (i = 0; i < SOURCE_ROWS*SOURCE_COLS; i = i + 1) begin
            source_mem[i] = 8'sd0;
        end
        for (window_idx = 0; window_idx < WINDOW_COUNT; window_idx = window_idx + 1) begin
            for (i = 0; i < INPUT_LOAD_COUNT; i = i + 1) begin
                selected_mem[window_idx][i] = 8'sd0;
            end
        end
        for (i = 0; i < TOTAL_OUTPUTS; i = i + 1) begin
            expected_mem[i] = 0;
        end

        input_fd = $fopen("CNN_test_data/Test/Input.txt", "r");
        if (input_fd == 0) begin
            $display("ERROR: cannot open CNN_test_data/Test/Input.txt");
            $finish;
        end
        for (i = 0; i < SOURCE_ROWS*SOURCE_COLS; i = i + 1) begin
            if ($fscanf(input_fd, "%d", tmp) != 1) begin
                $display("ERROR: not enough values in Input.txt at index %0d", i);
                $finish;
            end
            source_mem[i] = tmp[7:0];
        end
        $fclose(input_fd);

        // 数据选择：把 30x10 原始输入拆成 8 个 20x7 工作集
        // 2 个纵向起点(0,10) × 4 个横向起点(0,1,2,3)
        for (window_idx = 0; window_idx < WINDOW_COUNT; window_idx = window_idx + 1) begin
            row_base = (window_idx < 4) ? 0 : 10;
            col_base = window_idx % 4;
            for (row_idx = 0; row_idx < WINDOW_ROWS; row_idx = row_idx + 1) begin
                for (col_idx = 0; col_idx < WINDOW_COLS; col_idx = col_idx + 1) begin
                    source_idx = (row_base + row_idx) * SOURCE_COLS + (col_base + col_idx);
                    selected_mem[window_idx][row_idx*WINDOW_COLS + col_idx] = source_mem[source_idx];
                end
            end
        end

        output_fd = $fopen("CNN_test_data/Test/Out_Conv.txt", "r");
        if (output_fd == 0) begin
            $display("ERROR: cannot open CNN_test_data/Test/Out_Conv.txt");
            $finish;
        end
        for (i = 0; i < TOTAL_OUTPUTS; i = i + 1) begin
            if ($fscanf(output_fd, "%d", tmp) != 1) begin
                $display("ERROR: not enough values in Out_Conv.txt at index %0d", i);
                $finish;
            end
            expected_mem[i] = tmp;
        end
        $fclose(output_fd);

        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // 直接预装 8 个输入缓存，每个缓存对应一个 20x7 工作集
        // Icarus 不支持层级路径里的变量索引，需显式展开 8 组实例
        for (i = 0; i < INPUT_LOAD_COUNT; i = i + 1) begin
            dut.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer0[i] = selected_mem[0][i];
            dut.INPUT_BUFFER_GROUP_INST[0].u_input_buffer.buffer1[i] = selected_mem[0][i];
            dut.INPUT_BUFFER_GROUP_INST[1].u_input_buffer.buffer0[i] = selected_mem[1][i];
            dut.INPUT_BUFFER_GROUP_INST[1].u_input_buffer.buffer1[i] = selected_mem[1][i];
            dut.INPUT_BUFFER_GROUP_INST[2].u_input_buffer.buffer0[i] = selected_mem[2][i];
            dut.INPUT_BUFFER_GROUP_INST[2].u_input_buffer.buffer1[i] = selected_mem[2][i];
            dut.INPUT_BUFFER_GROUP_INST[3].u_input_buffer.buffer0[i] = selected_mem[3][i];
            dut.INPUT_BUFFER_GROUP_INST[3].u_input_buffer.buffer1[i] = selected_mem[3][i];
            dut.INPUT_BUFFER_GROUP_INST[4].u_input_buffer.buffer0[i] = selected_mem[4][i];
            dut.INPUT_BUFFER_GROUP_INST[4].u_input_buffer.buffer1[i] = selected_mem[4][i];
            dut.INPUT_BUFFER_GROUP_INST[5].u_input_buffer.buffer0[i] = selected_mem[5][i];
            dut.INPUT_BUFFER_GROUP_INST[5].u_input_buffer.buffer1[i] = selected_mem[5][i];
            dut.INPUT_BUFFER_GROUP_INST[6].u_input_buffer.buffer0[i] = selected_mem[6][i];
            dut.INPUT_BUFFER_GROUP_INST[6].u_input_buffer.buffer1[i] = selected_mem[6][i];
            dut.INPUT_BUFFER_GROUP_INST[7].u_input_buffer.buffer0[i] = selected_mem[7][i];
            dut.INPUT_BUFFER_GROUP_INST[7].u_input_buffer.buffer1[i] = selected_mem[7][i];
        end

        @(posedge clk);

        // 触发第一层计算
        start = 1'b1;
        @(posedge clk);
        start = 1'b0;

        wait (frame_done == 1'b1);
        @(posedge clk);

        // 逐点读取并比较 32 个通道输出
        out_rd_en = 1'b1;
        for (point = 0; point < OUTPUT_POINTS; point = point + 1) begin
            out_rd_addr = point[12:0];
            #1;
            for (ch = 0; ch < OUTPUT_CHANNELS; ch = ch + 1) begin
                actual = $signed(out_rd_data[ch*8 +: 8]);
                expected = expected_mem[ch*OUTPUT_POINTS + point];
                if (actual !== expected) begin
                    mismatch_count = mismatch_count + 1;
                    $display("Mismatch: point=%0d channel=%0d expected=%0d actual=%0d", point, ch, expected, actual);
                end
            end
            @(posedge clk);
        end
        out_rd_en = 1'b0;
        out_rd_addr = 13'b0;

        if (mismatch_count == 0) begin
            $display("Conv1 TB PASS: all %0d outputs matched Out_Conv.txt", TOTAL_OUTPUTS);
        end else begin
            $display("Conv1 TB FAIL: %0d mismatches found", mismatch_count);
        end

        $finish;
    end

endmodule