# Library Setup
# NOTE:
# - Keep standard-cell libraries in your external SMIC18 path.
# - Update SRAM macro libs to match current RTL instances:
#   S018V3EBCDSP_X36Y4D8_PR (144x8) and S018V3EBCDSP_X8Y4D32_PR (32x32).
set search_path "$search_path ../rtl ../rtl/cnn ../scripts ../../../SMIC18/lib ../../../SMIC18/lib/sram_144_8 ../../../SMIC18/lib/sram_32_32 ../../../SMIC18/lib/sram_288_8 ../../../SMIC18/lib/sram_576_8 ../../../SMIC18/lib/sram_1152_8 ../../../SMIC18/lib/sram_2560_8 ../../../SMIC18/mem ../work"
# SRAM Liberty 名需与 search_path 下实际文件一致（若仅有 *_tt_1.8_25.lib 则改回对应名）
set target_lib   "slow.lib S018V3EBCDSP_X36Y4D8_PR.lib S018V3EBCDSP_X8Y4D32_PR.lib S018V3EBCDSP_X72Y4D8_PR.lib S018V3EBCDSP_X144Y4D8_PR.lib S018V3EBCDSP_X288Y4D8_PR.lib S018V3EBCDSP_X640Y4D8_PR.lib SP018W_V1p5_max.lib"
set link_priority "* slow S018V3EBCDSP_X36Y4D8_PR S018V3EBCDSP_X8Y4D32_PR S018V3EBCDSP_X72Y4D8_PR S018V3EBCDSP_X144Y4D8_PR S018V3EBCDSP_X288Y4D8_PR S018V3EBCDSP_X640Y4D8_PR SP018W_V1p5_max"

#source read.tcl
# Read only the layer/top entry files. Submodules are pulled in via `include`
# inside each layer file to avoid duplicate module redefinition (PSR_15583).
set rtl_files {
	../rtl/cnn/cnn_top.v
	../rtl/cnn/global_ctrl.v
	../rtl/cnn/input_distributor.v
	../rtl/cnn/output_interface.v
	../rtl/cnn/conv1/conv1_layer.v
	../rtl/cnn/depthwise/depthwise_layer.v
	../rtl/cnn/pointwise/pointwise_layer.v
	../rtl/cnn/pooling/pooling.v
	../rtl/cnn/flatten/flatten.v
	../rtl/cnn/fc/fc_layer.v
	../rtl/cnn/sigmoid/sigmoid.v
}

foreach rtl $rtl_files {
	if {![file exists $rtl]} {
		puts stderr "ERROR: RTL file not found: $rtl"
		exit 2
	}
	read_design -format verilog $rtl
}

current_design cnn_top

link_design
make_unique
# 按服务器目录：cnn.sdc 与 zs.tcl 同在 scripts
source [file join [file dirname [info script]] cnn.sdc]

#Compile
optimize

#Clean-up
#Report
analyze_constraint -all_violators > ../reports/violators_clk_with_driving.rpt
analyze_area > ../reports/area_report_clk_with_driving.rpt
analyze_timing > ../reports/timing_report_clk_with_driving.rpt

###YBR
write_design -format verilog -hierarchy -o ../outputs/cnn_top_clk_with_driving.v
write_sdc ../outputs/cnn_top_clk_with_driving.sdc
# write_sdc 会把 false_path 展开成门级后会失效的寄存器名；ICC 用与约束源一致的 SDC
file copy -force [file join [file dirname [info script]] cnn.sdc] [file join [file dirname [info script]] ../outputs/cnn_top_clk_with_driving.sdc]

