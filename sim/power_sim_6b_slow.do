# power_sim_6b_slow.do - gate-level (post-implementation) simulation of test 6b with a
# 10x slower clock (CLK_PERIOD 200 ns = 5 MHz instead of 20 ns = 50 MHz), writing the VCD
# file for the Quartus Power Analyzer.
# (helper, not from the handout; the simulation and VCD commands follow Lab 1 section 5.7)
#
# Why: the Power Analyzer prints values >= 1 mW with only 3 decimals in W ("0.001"), but
# values < 1 mW with 3 significant digits ("2.75E-04"). At 5 MHz every module of this lab
# stays below 1 mW, so the hierarchy report keeps 3 significant digits. Dynamic power is
# proportional to the toggle rate, so it is scaled to Fmax exactly as the handout scales
# the 50 MHz result: P(Fmax) = P(5 MHz) x Fmax / 5 MHz. Every testbench delay is a
# multiple of CLK_PERIOD, so the design sees exactly the same cycles as at 50 MHz.
#
# Before running: compile the design in Quartus, then Processing > Start > Start EDA Netlist
# Writer (this writes simulation/questa/lab2.vo).
# Power Analyzer VCD window for this run (10x the 50 MHz window 21,465 - 534,860 ns):
#     start 214,650 ns, end 5,348,600 ns
# Usage at the QuestaSim prompt, inside the fpga folder:  do power_sim_6b_slow.do
# It does not modify lab2_tb.sv: test 6b runs from a temporary copy, lab2_tb_run.sv.
onbreak {resume}

set t 6b
set clk_ns 200

# Make a copy of the testbench with only test 6b uncommented and the slower clock
set fp [open lab2_tb.sv r]
set tb_lines [split [read $fp] "\n"]
close $fp
set active 0
set clk_done 0
set out {}
foreach l $tb_lines {
    if {[regexp {^// Test (\S+):} $l -> name]} {
        set active [expr {$name eq $t}]
    }
    if {[regexp {^[\s/]*(localparam TEST_IMAGE|localparam GOLDEN_RES|initial i_f =)} $l]} {
        set body [string trimleft $l "/ \t"]
        if {$active} { set l $body } else { set l "//$body" }
    }
    if {[regexp {^localparam CLK_PERIOD\s*=} $l]} {
        set l "localparam CLK_PERIOD = $clk_ns;\t\t\t\t\t// Power run only: 10x slower clock (power_sim_6b_slow.do)"
        set clk_done 1
    }
    lappend out $l
}
if {!$clk_done} {
    error "power_sim_6b_slow.do: 'localparam CLK_PERIOD' not found in lab2_tb.sv"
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
echo "===== Test 6b (gate level, 5 MHz clock): $result   (sim end time: $now) ====="
echo "VCD written to simulation/questa/lab2.vcd"
echo "Power Analyzer VCD window for this run: 214,650 ns - 5,348,600 ns"
