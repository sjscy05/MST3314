# Script step 1 - Data Setup and Basic Flow（顶层 cnn_top，与 ICC/design 网表一致）
#
if {![info exists physical_design_dir]} {
  set physical_design_dir [file dirname [file normalize [info script]]]
}
if {[info exists ::ICC_MW_DESIGN_LIB]} {
  set mw_design_lib [file normalize $::ICC_MW_DESIGN_LIB]
} else {
  set mw_design_lib [file normalize [file join [file dirname $physical_design_dir] cnn_top.mw]]
}
if {[info exists ::ICC_REPORTS_DIR]} {
  set reports_dir [file normalize $::ICC_REPORTS_DIR]
} else {
  set reports_dir [file normalize [file join [file dirname $physical_design_dir] reports]]
}
file mkdir $reports_dir
cd $physical_design_dir

# 先关掉本会话已打开的 MW 设计库，再删磁盘目录，避免 MWUI-290 / 状态错乱
catch {
  set _curmw [current_mw_lib]
  if {$_curmw ne ""} { close_mw_lib $_curmw }
}
exec rm -rf $mw_design_lib
#
############################################################
# Create Milkyway Design Library
############################################################
# Pad/SRAM 的 MW 参考库须含可读 .FRAM；MW-004 = 目录缺失或损坏须重装/拷贝 PDK（脚本无法生成 FRAM）
# IO .db 角标与 zs.tcl 一致 V1p5；mw 目录名须与 create_mw_lib 下列一致
create_mw_lib $mw_design_lib -open -technology $tech_file -mw_reference_library  "$mw_path/smic18_5ml $mw_path/SP018W_V1p5_5MT $mw_path/S018V3EBCDSP_X36Y4D8_PR $mw_path/S018V3EBCDSP_X8Y4D32_PR $mw_path/S018V3EBCDSP_X72Y4D8_PR $mw_path/S018V3EBCDSP_X144Y4D8_PR $mw_path/S018V3EBCDSP_X288Y4D8_PR $mw_path/S018V3EBCDSP_X640Y4D8_PR"

############################################################
# Load the netlist, constraints and controls.
############################################################
# 门级网表：MWNL-297 依赖 verilog_no_implicit_cell false（仅 Tcl 全局；勿 set_app_var→CMD-104）
# 若仍报 MWNL-297：先排除 MW-004 — mw_lib 里 Pad/SRAM 的 .FRAM 打不开则逻辑/物理不一致，环境未就绪。
set verilog_no_implicit_cell false
import_designs $verilog_file -format verilog -top cnn_top
############################################################
# Load TLU+ files
############################################################
set_tlu_plus_files -max_tluplus $tlup_max -min_tluplus $tlup_min -tech2itf_map  $tlup_map

check_library
check_tlu_plus_files
list_libs

source derive_pg.tcl
check_mv_design -power_nets

read_sdc $sdc_file
check_timing
report_timing_requirements
report_disable_timing
report_case_analysis
report_clock
report_clock -skew
redirect -tee [file join $reports_dir data_setup.timing] { report_timing }

source opt_ctrl.tcl
source zic_timing.tcl
#exec cat zic.timing
#remove_ideal_network [get_ports scan_en]
save_mw_cel -as 1_datasetup
