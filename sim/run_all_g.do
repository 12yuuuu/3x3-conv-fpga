# run_all_g.do - run all 12 lab2 test cases for version G (uses the dsp_sum4_9x9_p2 IP)
# (helper, not from the handout; the IP compile and -L libraries follow handout Appendix A)
# Usage at the QuestaSim prompt, inside the fpga folder:  do run_all_g.do
# It does not modify lab2_tb.sv: each test runs from a temporary copy, lab2_tb_run.sv.
onbreak {resume}

set tests {1 2 3a 3b 4a 4b 5a 5b 6a 6b 7a 7b}

set fp [open lab2_tb.sv r]
set tb_lines [split [read $fp] "\n"]
close $fp

vlib work
vlog dsp_sum4_9x9_p2/sim/dsp_sum4_9x9_p2.v dsp_sum4_9x9_p2/*/sim/*.v
vlog -sv lab2.sv

set summary {}
foreach t $tests {
    # Make a copy of the testbench with only test $t uncommented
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

    vlog -sv lab2_tb_run.sv
    vsim -L altera_mf_ver -L tennm_ver work.lab2_tb
    run -all

    # The testbench writes PASSED/FAILED as the last line of verilog_sim_log
    set fp [open verilog_sim_log r]
    set result [lindex [regexp -all -inline {TEST [A-Z]+} [read $fp]] end]
    close $fp
    lappend summary "Test $t: $result   (sim end time: $now)"
    quit -sim
}

echo "===== Summary ====="
foreach s $summary { echo $s }
