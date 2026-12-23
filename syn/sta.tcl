read_liberty syn/sky130_fd_sc_hd__tt_025C_1v80.lib
read_verilog syn/cpu_pipe_sky130.v
link_design cpu_pipe
read_sdc syn/cpu_pipe.sdc
puts "=== SETUP (max) ==="
report_checks -path_delay max -format full_clock_expanded
puts "=== HOLD (min) ==="
report_checks -path_delay min -format full_clock_expanded
puts "=== SUMMARY ==="
report_tns
report_wns
