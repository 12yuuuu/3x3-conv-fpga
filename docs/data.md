# Data

All numbers come from Quartus Prime Pro 23.2, QuestaSim and the Power Analyzer (Agilex 7 AGFB014R24B1I1V), and from CPU/GPU runs on a UG lab machine (Intel Core i7-11700, NVIDIA RTX 3070, g++ 12.2, CUDA 11.8). They are the same numbers as in my report. Units are in the column names.

| File | What it holds | One row is |
|---|---|---|
| `data/fpga/versions.csv` | compile results of the 13 versions (A–M) and the projected full-device numbers | one version |
| `data/fpga/power_summary.csv` | power and energy of every version | one version |
| `data/fpga/power_hierarchy_raw.csv` | raw Power Analyzer readings of each hierarchy node (50 MHz and 5 MHz runs) | one reading |
| `data/fpga/k_power_analyzer_summary.csv` | whole-chip Power Analyzer summary of version K | one item |
| `data/fpga/k_testbench_results.csv` | the 12 tests of version K and their end times | one test |
| `data/fpga/k_first_window_timeline.csv` | the first window of test 7a from S0 to S7 | one time point |
| `data/part2/runtime_table2.csv` | CPU/GPU runtimes and GOPS | one implementation and filter count |
| `data/part2/openmp_table2c.csv` | runtimes under different OpenMP settings | one setting and filter count |
| `data/part2/cpu_asm_counts_table2b.csv` | floating-point instructions in the compiled CPU functions | one function |
| `data/part2/platforms_table3.csv` | FPGA / CPU / GPU comparison | one platform |
| `data/roofline/*.csv` | roofline roofs, operating points and operational intensity | one roof / point / case |
| `cpu_gpu/results/*.txt` | raw output of `cpu_gpu/part2_all.sh` on the lab machine | |

## Measured, derived, estimated

- **Measured:** ALMs, DSP blocks, M20Ks, Fmax, simulation end times, Power Analyzer readings, CPU/GPU runtimes (mean of 20 runs).
- **Derived** with the formulas below: copies, full-device GOPS and power, GOPS/W, pJ per operation.
- **Estimated** from data sheets: the CPU and GPU compute roofs (marked in the `estimated` column).
- The Power Analyzer prints values of 1 mW or more only in 1 mW steps. For most versions the top level was therefore read from a 5 MHz run and multiplied by 10 (`yes, x10` in `power_hierarchy_raw.csv`). M20K power does not scale with the clock, so the sub-modules keep their 50 MHz values.
- Cycle counts: K is measured in QuestaSim (264,218 cycles for test 7a). A–J are derived from their pipeline latency, and L and M come from a cycle-accurate model.

## Formulas

```
ops per image       = 512 x 512 x 17 = 4,456,448
copies              = min over used resources of floor(device capacity / use per module)
                      device capacity: 487,200 ALMs, 4,510 DSP blocks, 7,110 M20Ks
time per image (us) = cycles of test 7a / Restricted Fmax (MHz)
GOPS per module     = ops per image / time per image
device GOPS         = copies x GOPS per module
P50 (mW)            = top level (50 MHz equivalent) + sub-modules (50 MHz)
P at Fmax (mW)      = P50 x Fmax / 50
device power (W)    = 4.296 + copies x P at Fmax / 1000
```

`analysis/projection.py` applies these formulas to the CSV files and checks every result against the report.

## Not included

- The full text output of every single CPU/GPU run was not kept; the CSV holds the averages used in the report. The two multithreaded rows are the best of four measurements; the first measurement is also listed and marked `no (superseded)`.
- The GPU 64-filter result, 577.5 GOPS, uses the unrounded runtime (0.4938 ms in the table gives 577.6).
