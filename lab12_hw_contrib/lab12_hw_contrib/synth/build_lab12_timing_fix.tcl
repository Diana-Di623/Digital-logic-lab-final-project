set root [file dirname [file dirname [file normalize [info script]]]]
if {[llength $argv] > 1} {
    error "Usage: vivado -mode batch -source synth/build_lab12_timing_fix.tcl -tclargs shell|hw_test|storage_test|expansion_test"
}
set mode shell
if {[llength $argv] == 1} {set mode [lindex $argv 0]}
switch -- $mode {
    shell   {set image [file join $root sw v4_image.hex]}
    hw_test {set image [file join $root sw hw_test.hex]}
    storage_test {set image [file join $root sw storage_test.hex]}
    expansion_test {set image [file join $root sw expansion_test.hex]}
    default {error "Unknown build mode: $mode. Use shell, hw_test, storage_test, or expansion_test."}
}

set out [file join $root build_timing_fix $mode]
file mkdir $out
set part xc7a100tcsg324-1
set top lab11_top
set font [file join $root rtl font.hex]
foreach memfile [list $image $font] {
    if {![file isfile $memfile]} {error "Missing memory image: $memfile"}
}

create_project lab12 [file join $out project] -part $part -force
set_property target_language Verilog [current_project]
set_property XPM_LIBRARIES {XPM_CDC XPM_MEMORY XPM_FIFO} [current_project]
add_files -norecurse [glob -directory [file join $root rtl] *.v]
add_files -norecurse [list [file join $root top lab11_top_v4.v]]
add_files -fileset constrs_1 -norecurse [list [file join $root constraints lab11_v4.xdc] \
    [file join $root constraints board_io.xdc] [file join $root constraints flash.xdc] \
    [file join $root constraints expansion.xdc]]
set_property top $top [current_fileset]

create_ip -name clk_wiz -vendor xilinx.com -library ip -module_name clk_wiz_25MHZ
set clock_ip [get_ips clk_wiz_25MHZ]
set_property -dict [list CONFIG.PRIM_SOURCE {No_buffer} \
    CONFIG.PRIM_IN_FREQ 100.000 CONFIG.CLKOUT1_REQUESTED_OUT_FREQ 25.000 \
    CONFIG.CLKOUT2_USED true CONFIG.CLKOUT2_REQUESTED_OUT_FREQ 200.000 \
    CONFIG.USE_LOCKED true CONFIG.USE_RESET true CONFIG.RESET_TYPE ACTIVE_HIGH] $clock_ip
generate_target all $clock_ip
synth_ip $clock_ip

create_ip -name mig_7series -vendor xilinx.com -library ip -module_name lab12_mig
set mig [get_ips lab12_mig]
set mig_dir [get_property IP_DIR $mig]
file copy -force [file join $root ip nexys_a7_ddr2.prj] [file join $mig_dir nexys_a7_ddr2.prj]
set_property -dict [list CONFIG.BOARD_MIG_PARAM Custom CONFIG.XML_INPUT_FILE nexys_a7_ddr2.prj] $mig
generate_target all $mig
synth_ip $mig
update_compile_order -fileset sources_1

synth_design -top $top -part $part \
    -generic [format {INIT_FILE="%s"} $image] \
    -generic [format {FONT_FILE="%s"} $font]

opt_design
# Only the first stage samples the calibration result from the MIG UI domain.
# Keep a one-UI-period data-path budget and normal timing for the second stage.
set calib_source_clock [get_clocks -quiet clk_pll_i]
set calib_first_d [get_pins -quiet -hierarchical -filter {NAME == "u_ddr/calib_sync_reg[0]/D"}]
if {[llength $calib_source_clock] != 1 || [llength $calib_first_d] != 1} {
    error {Could not identify clk_pll_i and u_ddr/calib_sync_reg[0]/D for the CDC constraint}
}
set_max_delay -datapath_only 12.308 -from $calib_source_clock -to $calib_first_d

place_design -directive Explore
phys_opt_design -directive Explore
route_design -directive Explore
phys_opt_design -directive Explore

report_utilization -file [file join $out utilization.rpt]
report_clock_networks -file [file join $out clocks.rpt]
report_timing_summary -report_unconstrained -max_paths 10 -file [file join $out timing.rpt]
report_cdc -details -file [file join $out cdc.rpt]
report_drc -file [file join $out drc.rpt]
set bitfile [file join $out lab12_${mode}.bit]
write_bitstream -force $bitfile
puts "Bitstream: $bitfile"
