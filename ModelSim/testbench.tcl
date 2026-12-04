# Compile and simulate the complete sequence, capture, RAM, game, and display path.
# Source this script from a scratch directory to keep generated files out of source.
set project_dir [file normalize [file join [file dirname [info script]] ..]]
if {![file exists work]} {
    vlib work
}
vlog $project_dir/rps/rps.v $project_dir/rps/vga.v
vlog $project_dir/rps/start/*.v $project_dir/rps/capture/*.v $project_dir/rps/bot/*.v
vlog $project_dir/rps/data/*.v $project_dir/rps/classifier/*.v
vlog $project_dir/ModelSim/testbench.v
vsim work.testbench
run -all
