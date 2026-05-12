// =============================================================================
// Flatten (Wide Interface)
// Input:  Pooling wide output (32 channels × 9 windows)
// Output: FC input buffer wide write (32 channels per cycle)
// =============================================================================
module flatten (
    input  wire        clk,
    input  wire        rst_n,
    // Wide input from pooling
    input  wire [255:0] in_data_wide,
    input  wire        in_valid,
    input  wire [3:0]  in_pool_idx,
    // Wide output to FC input buffer
    output reg  [255:0] out_data_wide,
    output reg         out_wr_en,
    output reg  [3:0]  out_pool_idx,
    // Status
    output reg         done
);

localparam TOTAL_WINDOWS = 9;

reg [3:0] write_counter;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        write_counter <= 4'b0;
        out_data_wide <= 256'b0;
        out_wr_en     <= 1'b0;
        out_pool_idx  <= 4'b0;
        done          <= 1'b0;
    end else begin
        out_wr_en <= 1'b0;
        done      <= 1'b0;

        if (in_valid) begin
            out_data_wide <= in_data_wide;
            out_wr_en     <= 1'b1;
            out_pool_idx  <= in_pool_idx;

            if (write_counter == TOTAL_WINDOWS - 1) begin
                write_counter <= 4'b0;
                done          <= 1'b1;
            end else begin
                write_counter <= write_counter + 1'b1;
            end
        end
    end
end

endmodule
