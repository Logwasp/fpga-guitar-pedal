# Create the Vivado project in vivado/ (git-ignored) at the repo root.
# Sources are linked from rtl/ and constraints/, not copied.
#
# Vivado Tcl console:  cd <repo>; source scripts/create_project.tcl
# Batch:               vivado -mode batch -source scripts/create_project.tcl
#
# Re-running this script deletes and recreates the project.

set repo_dir [file normalize [file join [file dirname [info script]] ..]]
set proj_dir [file join $repo_dir vivado]

create_project pedal $proj_dir -part xc7a35tcpg236-1 -force

# add_files links files in place. (import_files would copy them.)
set rtl_files [glob -nocomplain [file join $repo_dir rtl *.v]]
set xdc_files [glob -nocomplain [file join $repo_dir constraints *.xdc]]
if {[llength $rtl_files] == 0} { error "No .v files found in $repo_dir/rtl" }
if {[llength $xdc_files] == 0} { error "No .xdc files found in $repo_dir/constraints" }

add_files -norecurse -fileset sources_1 $rtl_files
add_files -norecurse -fileset constrs_1 $xdc_files

set_property top top [get_filesets sources_1]
update_compile_order -fileset sources_1

puts "Created project at $proj_dir/pedal.xpr"
puts "Linked [llength $rtl_files] RTL file(s) and [llength $xdc_files] constraint file(s)."
