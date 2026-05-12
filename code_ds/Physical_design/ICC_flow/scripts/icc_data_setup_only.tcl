# 仅 Data Setup：库设定 + run_data_setup.tcl（建库、导网表、SDC、save 1_datasetup）
# 用法：在 CNN/ICC/work 下启动 icc_shell，source CNN/ICC/scripts/icc_data_setup_only.tcl（或本仓库同名脚本拷到 scripts）
# 目录：CNN/ICC/{design,scripts,outputs,reports,work}；日志在 work，报告在 reports。
# - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
set ::ICC_VM_PROJECT_ROOT "/home/student/Desktop/Workspace/CNN"
set ::ICC_PDK_ROOT "/home/student/Desktop/Workspace/SMIC18"
set verilog_file [file normalize "$::ICC_VM_PROJECT_ROOT/ICC/design/cnn_top_clk_with_driving.v"]
set sdc_file     [file normalize "$::ICC_VM_PROJECT_ROOT/ICC/design/cnn_top_clk_with_driving.sdc"]
set ::ICC_MW_DESIGN_LIB [file normalize "$::ICC_VM_PROJECT_ROOT/ICC/cnn_top.mw"]
set ::ICC_REPORTS_DIR   [file normalize "$::ICC_VM_PROJECT_ROOT/ICC/reports"]
set ::ICC_OUTPUTS_DIR   [file normalize "$::ICC_VM_PROJECT_ROOT/ICC/outputs"]
set ::ICC_WORK_DIR      [file normalize "$::ICC_VM_PROJECT_ROOT/ICC/work"]

set icc_scripts_dir [file dirname [file normalize [info script]]]
set physical_design_dir $icc_scripts_dir
file mkdir $::ICC_REPORTS_DIR
file mkdir $::ICC_OUTPUTS_DIR
file mkdir $::ICC_WORK_DIR
cd $icc_scripts_dir
# MWNL-297：Pad 等在 verilog 里无 module；须在 link_library / import_designs 之前设 Tcl 全局变量。
# 禁止使用 set_app_var verilog_no_implicit_cell — ICC(O-2018) 会报 CMD-104（不是 application variable）。
set verilog_no_implicit_cell false

lappend search_path [file normalize "$::ICC_PDK_ROOT/db"]
lappend search_path [file normalize "$::ICC_VM_PROJECT_ROOT/ICC/scripts"]
lappend search_path [file normalize "$::ICC_VM_PROJECT_ROOT/ICC/design"]

set_app_var target_library "slow.db S018V3EBCDSP_X36Y4D8_PR.db S018V3EBCDSP_X8Y4D32_PR.db S018V3EBCDSP_X72Y4D8_PR.db S018V3EBCDSP_X144Y4D8_PR.db S018V3EBCDSP_X288Y4D8_PR.db S018V3EBCDSP_X640Y4D8_PR.db"
# Pad .db 紧跟在 * 后，便于与网表里 IO 单元名对齐
set_app_var link_library "* SP018W_V1p5_max.db slow.db S018V3EBCDSP_X36Y4D8_PR.db S018V3EBCDSP_X8Y4D32_PR.db S018V3EBCDSP_X72Y4D8_PR.db S018V3EBCDSP_X144Y4D8_PR.db S018V3EBCDSP_X288Y4D8_PR.db S018V3EBCDSP_X640Y4D8_PR.db"
set_min_library slow.db -min_version fast.db
set_min_library SP018W_V1p5_max.db -min_version SP018W_V1p5_min.db
set_min_library S018V3EBCDSP_X36Y4D8_PR.db -none
set_min_library S018V3EBCDSP_X8Y4D32_PR.db -none
set_min_library S018V3EBCDSP_X72Y4D8_PR.db -none
set_min_library S018V3EBCDSP_X144Y4D8_PR.db -none
set_min_library S018V3EBCDSP_X288Y4D8_PR.db -none
set_min_library S018V3EBCDSP_X640Y4D8_PR.db -none

set mw_path [file normalize "$::ICC_PDK_ROOT/mw_lib"]
set tech_file [file normalize "$::ICC_PDK_ROOT/tech/smic18_5lm.tf"]
set tlup_map [file normalize "$::ICC_PDK_ROOT/tlup/smic018_5lm_map"]
set tlup_max [file normalize "$::ICC_PDK_ROOT/tlup/smiclog018_5lm_cell_max.tluplus"]
set tlup_min [file normalize "$::ICC_PDK_ROOT/tlup/smiclog018_5lm_cell_min.tluplus"]
set_app_var sh_enable_page_mode false

source [file join $icc_scripts_dir run_data_setup.tcl]
