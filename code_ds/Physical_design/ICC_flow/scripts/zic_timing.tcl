if {![info exists ::ICC_REPORTS_DIR]} {
  set ::ICC_REPORTS_DIR [file normalize [file join [file dirname [file dirname [file normalize [info script]]]] reports]]
}
set_zero_interconnect_delay_mode true
redirect -tee [file join $::ICC_REPORTS_DIR data_setup_zic.timing] { report_timing }
set_zero_interconnect_delay_mode false
