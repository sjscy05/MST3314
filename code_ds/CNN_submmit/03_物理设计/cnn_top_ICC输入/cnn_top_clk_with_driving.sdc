#----------------------------------------------------------------------
# cnn_top — ICC / 物理综合用 SDC（与 syn_flow/constraints/cnn.sdc 语义一致）
# 说明：综合工具 write_sdc 会把 false_path 展开成具体寄存器单元名，门级重命名
#       后大量 get_cells 失效（ICC 报 UID-95）。此处固定为 all_registers 写法。
# Pad / IO: SMIC SP018W_V1p5（ICC link SP018W_V1p5_max.db）
#----------------------------------------------------------------------
set sdc_version 2.1
set_units -time ns -resistance kOhm -capacitance pF -voltage V -current mA -power mW

create_clock -name clk -period 10.000 -waveform {0.000 5.000} [get_ports clk]
set_clock_uncertainty 0.200 [get_clocks clk]
set_clock_transition 0.100 [get_clocks clk]

# 异步复位：不依赖门级寄存器命名
set_false_path -from [get_ports rst_n] -to [all_registers]

set_input_delay -clock [get_clocks clk] -max 2.000 [get_ports {start input_valid output_ready config_done input_data_wide[*]}]
set_input_delay -clock [get_clocks clk] -min 0.200 [get_ports {start input_valid output_ready config_done input_data_wide[*]}]
set_input_transition 0.200 [get_ports {start input_valid output_ready config_done input_data_wide[*]}]

set_output_delay -clock [get_clocks clk] -max 2.000 [get_ports {output_data[*] output_valid input_ready fifo_full fifo_empty fifo_almost_full fifo_almost_empty irq_out}]
set_output_delay -clock [get_clocks clk] -min 0.200 [get_ports {output_data[*] output_valid input_ready fifo_full fifo_empty fifo_almost_full fifo_almost_empty irq_out}]
set_load 0.050 [get_ports {output_data[*] output_valid input_ready fifo_full fifo_empty fifo_almost_full fifo_almost_empty irq_out}]

set_max_transition 0.800 [current_design]
set_max_fanout 20 [current_design]
