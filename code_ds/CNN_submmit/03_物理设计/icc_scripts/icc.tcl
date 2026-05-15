# ICC 读门级网表 + SDC + 工艺库即可，不需要原始 RTL。
# 虚拟机目录（无 Physical_design 这一级）：CNN/ICC/{design,scripts,outputs,reports,work} + cnn_top.mw
# 日志在 work；报告在 reports；GDS/DEF/verilog 在 outputs。脚本放在 ICC/scripts，icc_shell 在此 source。
# - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
set ::ICC_VM_PROJECT_ROOT "/home/student/Desktop/Workspace/CNN"
# SRAM 等逻辑库 .db 与 MW 参考库：虚拟机下同级目录 .../SMIC18/db 与 .../SMIC18/mw_lib（勿与 ~/Desktop 混用）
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
# 必须 cd 到脚本目录：run_data_setup 等里有「source derive_pg.tcl」等相对 source，cwd 若在 work 会找不到文件。
# 参考 ICC/scripts/icc.tcl 也是在 scripts 侧工作。需要 command.log 落在 work 时在 shells 外加 -log 或启动后再切换。
cd $icc_scripts_dir
set verilog_no_implicit_cell false

lappend search_path [file normalize "$::ICC_PDK_ROOT/db"]
lappend search_path [file normalize "$::ICC_VM_PROJECT_ROOT/ICC/scripts"]
lappend search_path [file normalize "$::ICC_VM_PROJECT_ROOT/ICC/design"]

# Logic Library settings（与综合网表中 SRAM 宏一致）
# SRAM .db 与 SMIC18/db 目录一致；另有 *_tt_1.8_25.db 仅为角标文件名差异。
set_app_var target_library "slow.db S018V3EBCDSP_X36Y4D8_PR.db S018V3EBCDSP_X8Y4D32_PR.db S018V3EBCDSP_X72Y4D8_PR.db S018V3EBCDSP_X144Y4D8_PR.db S018V3EBCDSP_X288Y4D8_PR.db S018V3EBCDSP_X640Y4D8_PR.db"
# IO 与 syn/scripts/zs.tcl 一致用 V1p5
set_app_var link_library "* SP018W_V1p5_max.db slow.db S018V3EBCDSP_X36Y4D8_PR.db S018V3EBCDSP_X8Y4D32_PR.db S018V3EBCDSP_X72Y4D8_PR.db S018V3EBCDSP_X144Y4D8_PR.db S018V3EBCDSP_X288Y4D8_PR.db S018V3EBCDSP_X640Y4D8_PR.db"
set_min_library slow.db -min_version fast.db
set_min_library SP018W_V1p5_max.db -min_version SP018W_V1p5_min.db
set_min_library S018V3EBCDSP_X36Y4D8_PR.db -none
set_min_library S018V3EBCDSP_X8Y4D32_PR.db -none
set_min_library S018V3EBCDSP_X72Y4D8_PR.db -none
set_min_library S018V3EBCDSP_X144Y4D8_PR.db -none
set_min_library S018V3EBCDSP_X288Y4D8_PR.db -none
set_min_library S018V3EBCDSP_X640Y4D8_PR.db -none

# Physical Library（与 ICC_PDK_ROOT 下 mw_lib / tech / tlup 一致）
set mw_path [file normalize "$::ICC_PDK_ROOT/mw_lib"]
set tech_file [file normalize "$::ICC_PDK_ROOT/tech/smic18_5lm.tf"]
set tlup_map [file normalize "$::ICC_PDK_ROOT/tlup/smic018_5lm_map"]
set tlup_max [file normalize "$::ICC_PDK_ROOT/tlup/smiclog018_5lm_cell_max.tluplus"]
set tlup_min [file normalize "$::ICC_PDK_ROOT/tlup/smiclog018_5lm_cell_min.tluplus"]
set_app_var sh_enable_page_mode false

# 若只想 Data Setup：source icc_data_setup_only.tcl
source [file join $icc_scripts_dir run_data_setup.tcl]
source [file join $icc_scripts_dir run_design_planning.tcl]
source [file join $icc_scripts_dir run_placement.tcl]
source [file join $icc_scripts_dir run_cts.tcl]
source [file join $icc_scripts_dir run_route.tcl]
source [file join $icc_scripts_dir run_finishing.tcl]
