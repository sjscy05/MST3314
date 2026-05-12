#gui_set_current_task -name {Design Planning}
if {![info exists ::ICC_REPORTS_DIR]} {
  set ::ICC_REPORTS_DIR [file normalize [file join [file dirname [file dirname [file normalize [info script]]]] reports]]
}
if {![info exists ::ICC_OUTPUTS_DIR]} {
  set ::ICC_OUTPUTS_DIR [file normalize [file join [file dirname [file dirname [file normalize [info script]]]] outputs]]
}

######################################################################
# Initialize Floorplan
######################################################################
# Create corners and P/G pads and define all pad cell locations:
source pad_cell_cons_cnn_top.tcl
#initialize_floorplan -core_utilization 0.8 -left_io2core 30.0 -bottom_io2core 30.0 -right_io2core 30.0 -top_io2core 30.0
create_floorplan -core_utilization 0.48 -left_io2core 30.0 -bottom_io2core 30.0 -right_io2core 30.0 -top_io2core 30.0 
#-control_type width_and_height -core_width 1500 -core_height 500

source derive_pg.tcl
save_mw_cel -as 2_1_floorplan_init

# 宏（SRAM）为硬宏：ICC 不会像优化标准单元那样自动求「全局最优」摆宏位置；
# create_fp_placement 主要优化标准单元相对已放置的宏；宏坐标通常需 floorplan 经验或专用宏布局工具。
# 若需微调：import 后 report_cell -physical [get_cells -hier -filter "is_hard_macro==true"]，再写 move_objects。

## Create placement blockage around the macro to avoid DRC violations
##  1. You can create the placement blockage in the GUI:
##	i. In the menu, find "Floorplan" -- "Create placement blockage ..."
##	ii. In the layout window, use the mouse to create the placement blockage 
##  2. Or, you can use commands, for example:
	source create_macro_placement_blockage.tcl
set_attribute [all_macro_cells] is_placed true
set_attribute [all_macro_cells] is_fixed true
save_mw_cel -as 2_2_floorplan_macro


### Build the power plan structure
source pns.tcl
commit_fp_rail
preroute_instances
preroute_standard_cells -fill_empty_rows -remove_floating_pieces
analyze_fp_rail -nets {VDD VSS} -voltage_supply 1.98 -pad_masters {PVSS1W PVDD1W}
save_mw_cel -as 2_3_floorplan_pns

set_pnet_options -complete "METAL4 METAL5"
create_fp_placement -timing_driven -no_hierarchy_gravity
route_zrt_global

#Perform timing analysis
redirect -tee [file join $::ICC_REPORTS_DIR floorplan.timing] { report_timing }
save_mw_cel -as 2_4_floorplan_complete

remove_placement -object_type standard_cell
write_def -version 5.6 -placed -all_vias -blockages -routed_nets -specialnets -rows_tracks_gcells -output [file join $::ICC_OUTPUTS_DIR cnn_top.def]
