# Design versions A–M

Every version has the same ports as the final design (`rtl/lab2.sv`, version K). Version K is not repeated here.

| Version | File | Change | DSP IP | Filters it supports |
|---|---|---|---|---|
| A | `lab2_a.sv` | baseline: 9 multipliers, line buffers in M20K, adder tree (Quartus uses a 3rd DSP for the 9th product) | – | any 3x3 |
| B | `lab2_b.sv` | 9th product moved to ALMs: 2 DSPs | – | any 3x3 |
| C | `lab2_c.sv` | x-symmetry with the DSP pre-adder (only 2 multipliers per DSP in that mode): 3 DSPs | – | x-symmetric |
| D | `lab2_d.sv` | x-symmetry as six 9x9 products in 2 DSPs; pixels added in ALMs | – | x-symmetric |
| E | `lab2_e.sv` | B with registers around the DSPs in RTL | – | any 3x3 |
| F | `lab2_f.sv` | both DSPs from the Native Fixed Point DSP IP, input and output registers on | `dsp_sum4_9x9` | any 3x3 |
| G | `lab2_g.sv` | F with the IP's two pipeline registers on: DSP at its 1.043 ns limit | `dsp_sum4_9x9_p2` | any 3x3 |
| H | `lab2_h.sv` | one DSP for rows 0–1; row-2 products from a table in a second M20K | `dsp_sum4_9x9_p2` | x-symmetric |
| I | `lab2_i.sv` | H with the table written once, exact widths | `dsp_sum4_9x9_p2` | x-symmetric |
| J | `lab2_j.sv` | I with the constant folded into the table | `dsp_sum4_9x9_p2` | x-symmetric |
| L | `lab2_l.sv` | no DSP: gates and shifts for a, b, c in {0, -1}, d in {0..15} (discussion only) | – | test filters only |
| M | `lab2_m.sv` | L with d in {0, 1, 4, 5, 8, 9} and a 7-adder tree (discussion only) | – | test filters only |

Results of every version are in `data/fpga/versions.csv` and in the main README.

GenAI note (from my report): I wrote version A myself. Claude Opus 5.5 drafted the SystemVerilog of versions B–M after I chose each change; I checked the code and the results and decided the next step.
