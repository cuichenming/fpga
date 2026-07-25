# Portable Vivado 2023.2 project recreation script.
# Run from Tcl Console:
#   cd <this folder>
#   source create_project_k230.tcl

set script_dir [file dirname [file normalize [info script]]]
set project_dir [file join $script_dir vivado_recreated]

create_project dacfpga_k230 $project_dir -part xc7a200tfbg484-2 -force

add_files [list \
    [file join $script_dir dacfpga.srcs/sources_1/new/amplitude_code_mapper.v] \
    [file join $script_dir dacfpga.srcs/sources_1/new/lt7689_uart_ui.v] \
    [file join $script_dir dacfpga.srcs/sources_1/new/multi_waveform_dds.v] \
    [file join $script_dir dacfpga.srcs/sources_1/new/k230_uart_rx.v] \
    [file join $script_dir dacfpga.srcs/sources_1/new/k230_vision_parser.v] \
    [file join $script_dir dacfpga.srcs/sources_1/new/k230_waveform_control.v] \
    [file join $script_dir dacfpga.srcs/sources_1/new/dac.v]]

add_files -fileset constrs_1 [file join $script_dir dacfpga.srcs/constrs_1/new/dac.xdc]

add_files -fileset sim_1 [list \
    [file join $script_dir dacfpga.srcs/sim_1/new/tb_k230_uart_integration.v] \
    [file join $script_dir dacfpga.srcs/sim_1/new/tb_multi_waveform_dds.v] \
    [file join $script_dir dacfpga.srcs/sim_1/new/tb_amplitude_code_mapper.v]]

set_property top dac [current_fileset]
set_property top tb_k230_uart_integration [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
puts "Created portable project: $project_dir/dacfpga_k230.xpr"
