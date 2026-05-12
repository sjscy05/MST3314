#==============================================================
# SDC constraints for cnn_top
# Design: single clock domain CNN pipeline
# Clock assumption: 100 MHz (from testbench CLK_PERIOD=10ns)
#
# IO / Pad library corner for ICC backend: SMIC SP018W_V1p5 (V1p5).
# (Lab flow: align naming with V1p5 mw_lib/db; synthesis may still use V1p8 .lib only.)
#==============================================================

set sdc_version 2.1
set_units -time ns -resistance kOhm -capacitance pF -voltage V -current mA -power mW

#-----------------------------
# Clock
#-----------------------------
create_clock -name clk -period 10.000 [get_ports clk]
set_clock_uncertainty 0.200 [get_clocks clk]
set_clock_transition 0.100 [get_clocks clk]

#-----------------------------
# Reset handling
# rst_n is asynchronous active-low reset.
# Remove async reset paths from timing closure.
#-----------------------------
set_false_path -from [get_ports rst_n] -to [all_registers]

#-----------------------------
# Input constraints (synchronous to clk)
#-----------------------------
set_input_delay -clock [get_clocks clk] -max 2.000 [get_ports {start input_valid output_ready config_done input_data_wide[*]}]
set_input_delay -clock [get_clocks clk] -min 0.200 [get_ports {start input_valid output_ready config_done input_data_wide[*]}]
set_input_transition 0.200 [get_ports {start input_valid output_ready config_done input_data_wide[*]}]

#-----------------------------
# Output constraints (captured by external logic with same clk)
#-----------------------------
set_output_delay -clock [get_clocks clk] -max 2.000 [get_ports {output_data[*] output_valid input_ready fifo_full fifo_empty fifo_almost_full fifo_almost_empty irq_out}]
set_output_delay -clock [get_clocks clk] -min 0.200 [get_ports {output_data[*] output_valid input_ready fifo_full fifo_empty fifo_almost_full fifo_almost_empty irq_out}]
set_load 0.050 [get_ports {output_data[*] output_valid input_ready fifo_full fifo_empty fifo_almost_full fifo_almost_empty irq_out}]

#-----------------------------
# Global design constraints
#-----------------------------
set_max_transition 0.800 [current_design]
set_max_fanout 20 [current_design]

