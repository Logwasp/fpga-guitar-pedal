# Build a stage: synthesis, implementation, bitstream. Then copy the outputs
# into the repo with the handoff's names:
#   bitstreams/<stage>.bit
#   reports/<stage>_utilization.txt
#   reports/<stage>_timing.txt
# It also writes vivado/<stage>.mcs for programming the board's flash.
#
# Batch:               vivado -mode batch -source scripts/build_stage.tcl -tclargs stage1_led_test
# Vivado Tcl console:  set argv stage1_led_test; source scripts/build_stage.tcl
#
# Run scripts/create_project.tcl first.

if {[llength $argv] != 1} {
    error "Usage: build_stage.tcl <stage name>, for example stage1_led_test"
}
set stage [lindex $argv 0]
if {![regexp {^stage[0-9]+[a-z]?_[a-z0-9_]+$} $stage]} {
    error "Stage name '$stage' must look like stageN_short_name or stageNx_short_name"
}

set repo_dir [file normalize [file join [file dirname [info script]] ..]]
set proj_file [file join $repo_dir vivado pedal.xpr]

# Use the open project if there is one, otherwise open it.
if {[current_project -quiet] eq ""} {
    if {![file exists $proj_file]} {
        error "No project at $proj_file. Run scripts/create_project.tcl first."
    }
    open_project $proj_file
}

# Link any rtl/ or constraints/ files added since the project was created.
foreach {fileset pattern} [list sources_1 [file join $repo_dir rtl *.v] \
                                constrs_1 [file join $repo_dir constraints *.xdc]] {
    foreach f [glob -nocomplain $pattern] {
        if {[llength [get_files -quiet [file normalize $f]]] == 0} {
            add_files -norecurse -fileset $fileset $f
            puts "Linked new file $f"
        }
    }
}
update_compile_order -fileset sources_1

# Synthesis
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    error "Synthesis failed. See the synth_1 log in vivado/."
}

# Implementation and bitstream
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    error "Implementation or bitstream failed. See the impl_1 log in vivado/."
}

# Reports
open_run impl_1
file mkdir [file join $repo_dir reports]
set util_file   [file join $repo_dir reports ${stage}_utilization.txt]
set timing_file [file join $repo_dir reports ${stage}_timing.txt]
report_utilization -file $util_file
report_timing_summary -file $timing_file

# Bitstream
set top_name [get_property top [get_filesets sources_1]]
set bit_src  [file join [get_property DIRECTORY [get_runs impl_1]] ${top_name}.bit]
set bit_dst  [file join $repo_dir bitstreams ${stage}.bit]
file mkdir [file join $repo_dir bitstreams]
file copy -force $bit_src $bit_dst

# Flash image (stays in vivado/, not committed). The Basys 3 flash is 32 Mbit.
set mcs_file [file join $repo_dir vivado ${stage}.mcs]
write_cfgmem -force -format mcs -size 4 -interface SPIx4 \
    -loadbit "up 0x00000000 $bit_dst" -file $mcs_file

# Timing check
set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]

puts ""
puts "Build finished: $stage"
puts "  Bitstream:   $bit_dst"
puts "  Utilization: $util_file"
puts "  Timing:      $timing_file"
puts "  Flash image: $mcs_file"
puts "  WNS = $wns ns, WHS = $whs ns"
if {$wns < 0 || $whs < 0} {
    puts "WARNING: timing is not met. Report this before testing on the board."
}
