# IC Compiler — placement (cnn_top)
if {![info exists ::ICC_REPORTS_DIR]} {
  set ::ICC_REPORTS_DIR [file normalize [file join [file dirname [file dirname [file normalize [info script]]]] reports]]
}
report_ignored_layers
report_pnet_options
source ndr.tcl
check_physical_design -stage pre_place_opt
check_physical_constraints
save_mw_cel -as 3_1_place_setup
#set_separate_process_options -placement false
place_opt
redirect -tee [file join $::ICC_REPORTS_DIR placement.timing] { report_timing }
report_design -physical
report_qor
report_power
save_mw_cel -as 3_2_place_complete
