# ZenSyn synthesis script (V1p8 library version)
# Uses SP018W_V1p8_max.lib

set search_path "$search_path ../rtl ../rtl/cnn ../scripts ../../../SMIC18/lib ../../../SMIC18/lib/sram_144_8 ../../../SMIC18/lib/sram_32_32 ../../../SMIC18/lib/sram_288_8 ../../../SMIC18/lib/sram_576_8 ../../../SMIC18/lib/sram_1152_8 ../../../SMIC18/lib/sram_2560_8 ../../../SMIC18/mem ../work"
set target_lib   "slow.lib S018V3EBCDSP_X36Y4D8_PR.lib S018V3EBCDSP_X8Y4D32_PR.lib S018V3EBCDSP_X72Y4D8_PR.lib S018V3EBCDSP_X144Y4D8_PR.lib S018V3EBCDSP_X288Y4D8_PR.lib S018V3EBCDSP_X640Y4D8_PR.lib SP018W_V1p8_max.lib"
set link_priority "* slow S018V3EBCDSP_X36Y4D8_PR S018V3EBCDSP_X8Y4D32_PR S018V3EBCDSP_X72Y4D8_PR S018V3EBCDSP_X144Y4D8_PR S018V3EBCDSP_X288Y4D8_PR S018V3EBCDSP_X640Y4D8_PR SP018W_V1p8_max"

# Fail fast: ensure key version lib exists in search_path
if {[llength [glob -nocomplain "../../../SMIC18/lib/SP018W_V1p8_max.lib"]] == 0} {
	puts stderr "ERROR: Missing ../../../SMIC18/lib/SP018W_V1p8_max.lib for zs_v1p8.tcl"
	exit 2
}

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
set sdc_file [file join [file dirname [info script]] cnn_v1p8.sdc]
if {![file exists $sdc_file]} {
	puts stderr "ERROR: Missing constraint file $sdc_file"
	exit 2
}
source $sdc_file

optimize

analyze_constraint -all_violators > ../reports/violators_clk_with_driving_v1p8.rpt
analyze_area > ../reports/area_report_clk_with_driving_v1p8.rpt
analyze_timing > ../reports/timing_report_clk_with_driving_v1p8.rpt

write_design -format verilog -hierarchy -o ../outputs/cnn_top_clk_with_driving_v1p8.v
write_sdc ../outputs/cnn_top_clk_with_driving_v1p8.sdc
file copy -force [file join [file dirname [info script]] cnn_v1p8.sdc] [file join [file dirname [info script]] ../outputs/cnn_top_clk_with_driving_v1p8.sdc]
