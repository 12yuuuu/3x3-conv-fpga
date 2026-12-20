# power_sim_6b.do - gate-level (post-implementation) simulation of test 6b that writes the VCD
# file for the Quartus Power Analyzer.
# (helper, not from the handout; the simulation and VCD commands follow Lab 1 section 5.7)
# Before running: compile the design in Quartus, then Processing > Start > Start EDA Netlist Writer
# (this writes simulation/questa/lab2.vo).
# Usage at the QuestaSim prompt, inside the fpga folder:  do power_sim_6b.do
# It does not modify lab2_tb.sv: test 6b runs from a temporary copy, lab2_tb_run.sv.
onbreak {resume}

set t 6b

# Make a copy of the testbench with only test 6b uncommented
set fp [open lab2_tb.sv r]
set tb_lines [split [read $fp] "\n"]
close $fp
set active 0
set out {}
foreach l $tb_lines {
    if {[regexp {^// Test (\S+):} $l -> name]} {
        set active [expr {$name eq $t}]
    }
    if {[regexp {^[\s/]*(localparam TEST_IMAGE|localparam GOLDEN_RES|initial i_f =)} $l]} {
        set body [string trimleft $l "/ \t"]
        if {$active} { set l $body } else { set l "//$body" }
    }
    lappend out $l
}
set fp [open lab2_tb_run.sv w]
puts -nonewline $fp [join $out "\n"]
close $fp

vlib work
vlog simulation/questa/lab2.vo
vlog -sv lab2_tb_run.sv
vsim -voptargs="+acc" -L altera_ver -L altera_lnsim_ver -L tennm_ver -L altera_mf_ver work.lab2_tb
vcd file simulation/questa/lab2.vcd
vcd add -r lab2_tb/*
run -all
vcd flush

set fp [open verilog_sim_log r]
set result [lindex [regexp -all -inline {TEST [A-Z]+} [read $fp]] end]
close $fp
echo "===== Test 6b (gate level): $result   (sim end time: $now) ====="
echo "VCD written to simulation/questa/lab2.vcd"
