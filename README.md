# One DSP Is Enough: A Symmetry-Packed 3×3 Convolution Engine on Agilex 7

![SystemVerilog](https://img.shields.io/badge/SystemVerilog-RTL-1f6feb)
![Quartus Prime Pro 23.2](https://img.shields.io/badge/Quartus%20Prime%20Pro-23.2-0071c5)
![QuestaSim](https://img.shields.io/badge/QuestaSim-RTL%20%2B%20gate--level-5c2d91)
![Agilex 7](https://img.shields.io/badge/FPGA-Agilex%207-0071c5)
![C++ / CUDA / OpenMP](https://img.shields.io/badge/CPU%2FGPU-C%2B%2B%20%C2%B7%20CUDA%20%C2%B7%20OpenMP-555555)
![Result](https://img.shields.io/badge/projected-72.9%20TOPS%20%C2%B7%20546%20GOPS%2FW-2ea44f)

An image filter on an FPGA is only as fast as the number of engines that fit on the chip times the speed of each one, and the DSP blocks usually run out first. I built 13 versions of a streaming 3×3 convolution engine on Agilex 7; the final one uses the filter's symmetry to put all multiplications into one DSP block and runs it at its 958.77 MHz limit. 4,510 copies fill every DSP for a projected 72.9 TOPS at 546 GOPS/W, 5.8× my first version and 100–1,500× the measured CPU and GPU, if memory can supply 4.4–8.6 TB/s.

![Throughput and power of all versions](docs/figures/throughput_power.png)

*Fig. 1. Projected full-device throughput and power of all 13 versions. K is the submitted design; L and M (no DSP) work only for the test filters and are discussion only.*

## 1. Problem and research questions

The engine convolves a 512-pixel-wide, zero-padded 8-bit grayscale image with a 3×3 filter of 8-bit signed coefficients. It takes up to one pixel per cycle with a valid/ready handshake and must keep every result when the next block stalls. The figure of merit is the projected throughput of the whole chip: copies that fit × operations per second of one copy, with 17 operations (9 multiplications, 8 additions) counted per output pixel.

| | Research question | Short answer |
|---|---|---|
| RQ1 | How many engines fit on one chip, and which resource runs out first? | **4,510 copies** of K (101 ALMs, 1 DSP, 1 M20K each). The DSP blocks run out first; the chip would be at 100% DSPs, 93.5% ALMs and 63.4% M20Ks. |
| RQ2 | How fast can a DSP block run, and what does it take? | **958.77 MHz** (1.043 ns), but only with all four register levels inside the block. Registers in RTL left it at 521.65 MHz. Same 2 DSPs, **+84%** throughput (E → G). |
| RQ3 | How much do the filter's symmetries save? | With x- and y-symmetry, 9 coefficients become 4 values, so **one sum-of-four DSP** does all products: 72.9 TOPS vs. 36.5 (best general design) and 57.5 (best x-symmetric design). |
| RQ4 | How does the FPGA compare with the CPU and GPU? | 72,932 vs. 55.48 (CPU) and 577.5 (GPU) GOPS; 546 vs. 0.854 and 2.63 GOPS/W. But feeding 4,510 copies needs **4.4–8.6 TB/s**, so a real system is memory-bound long before that. |
| RQ5 | Why is the "vectorized" CPU code slower than the plain loops at -O3? | It uses `vdpps`, which can start only once every 4 cycles: ≥ 12 cycles per pixel vs. ≥ 9 for 18 simple operations. Neither version computes several pixels at once. |

## 2. Design (version K)

![Datapath of version K](docs/figures/k_datapath.png)

*Fig. 2. Datapath of version K, stages S0–S7. u = unsigned, s = signed, widths in bits.*

**Data flow.** Two 514-pixel line buffers give the pixel one row and two rows above the incoming pixel; Quartus packs both into a single M20K. A column counter (0–513) and a row counter (saturating at 2) mark when a full 3×3 window is ready, and a valid bit follows each result through the pipeline.

**Back-pressure.** `o_ready = i_ready`, and every pipeline register, the DSP's internal registers included, has the same clock enable. When the next block stalls, the whole pipeline holds, so no result is lost and no output buffer is needed.

**Four products in one DSP block.** All test filters are symmetric in x and in y, so

```
    | a b a |
F = | c d c |      y = a·C + b·E + c·M + d·P
    | a b a |      C = sum of the 4 corners, E = top + bottom, M = left + right, P = centre
```

One Agilex 7 DSP block in sum-of-four 9×9 mode multiplies four signed 9-bit pairs and adds them. C, E and M are too large for signed 9 bits, so they are recoded first: E − 256 and M − 256 (only the top bit is inverted), and the corners use 2a × (⌊C/2⌋ − 256). Stage S6 adds back 256(2a + b + c), plus a when C is odd.

**Reused vertical sums.** Each new column's top + bottom sum is stored and reused by the next two windows, so only 5 of the 9 window registers are read and synthesis removes the rest.

**Timing.** S0 accepts the pixel, S1 does the pre-adds, S2–S5 are the four registers inside the DSP block, S6 adds the offset and S7 clips to 0–255. A result leaves 7 cycles after the pixel that completes its window.

![Control of version K](docs/figures/k_control.png)

*Fig. 3. Control of version K: handshake, window counters and valid bits.*

### Verification

The RTL passes all 12 tests of the course testbench in QuestaSim, and test 6b also passes with the post-fit netlist used for the power estimate. Test 7a (512×512 image, edge filter) takes 264,218 cycles for 264,196 padded pixels; the other 22 cycles are reset, the 7-cycle latency of the last output and the stalls the testbench inserts.

![Back-pressure waveform](docs/figures/wave_backpressure.png)

*Fig. 4. Back-pressure: while `i_ready` = 0, every register holds (o_y = 91, column counter 266).*

## 3. Results

Setup: Quartus Prime Pro 23.2, Agilex 7 AGFB014R24B1I1V (487,200 ALMs, 4,510 DSP blocks, 7,110 M20Ks), virtual I/O pins, 1 ns target clock. ALMs exclude the 47 virtual-I/O ALMs. Power: Power Analyzer with a VCD file from gate-level simulation of test 6b, scaled to Fmax; the rest of the chip (4.296 W) is counted once.

| Ver. | Change | ALMs | DSP | M20K | Fmax (MHz) | Copies (limit) | TOPS | GOPS/W |
|---|---|---:|---:|---:|---:|---|---:|---:|
| A | baseline: 9 multipliers, adder tree | 106 | 3 | 2 | 494.56 | 1,503 (DSP) | 12.5 | 365 |
| B | 9th product in ALMs | 148 | 2 | 2 | 521.65 | 2,255 (DSP) | 19.8 | 380 |
| C | x-symmetry with the DSP pre-adder | 98 | 3 | 2 | 452.08 | 1,503 (DSP) | 11.5 | 315 |
| D | x-symmetry, pixels added in ALMs | 109 | 2 | 1 | 521.65 | 2,255 (DSP) | 19.8 | 427 |
| E | B + RTL registers around the DSPs | 158 | 2 | 1 | 521.65 | 2,255 (DSP) | 19.8 | 384 |
| F | DSP IP, input + output registers | 161 | 2 | 1 | 834.72 | 2,255 (DSP) | 31.7 | 411 |
| G | DSP IP, all four register levels | 170 | 2 | 1 | 958.77 | 2,255 (DSP) | 36.5 | 364 |
| H | 1 DSP + products from an M20K table | 147 | 1 | 2 | 957.85 | 3,314 (ALM) | 53.5 | 395 |
| I | H, table written once, exact widths | 141 | 1 | 2 | 958.77 | 3,455 (ALM) | 55.9 | 404 |
| J | I, constant folded into the table | 133 | 1 | 2 | 958.77 | 3,555 (M20K) | 57.5 | 375 |
| **K** | **x/y-symmetry: 4 products in 1 DSP (final)** | **101** | **1** | **1** | **958.77** | **4,510 (DSP)** | **72.9** | **546** |
| L | no DSP, restricted coefficients | 110 | 0 | 1 | 1000.00 | 4,429 (ALM) | 74.7 | 601 |
| M | L with fewer centre values | 99 | 0 | 1 | 1000.00 | 4,921 (ALM) | 83.0 | 673 |

![All versions](docs/figures/versions_multipanel.png)

*Fig. 5. Clock, resources, throughput and efficiency of every version. Shaded: L and M, discussion only.*

### RQ1: What fills the chip

The goal is to raise Fmax and to cut one copy's resources while keeping the three resources balanced. Packing four products into one DSP block (A → K) took the DSPs per copy from 3 to 1. The table versions H–J then ran out of ALMs and M20Ks first, so K removes the table and reuses the vertical sums until it needs only 101 ALMs. ALMs would limit the copies only above 108 per module, so in K the DSP blocks are the limit again, at one per copy.

### RQ2: Running the DSP block at its limit

A DSP block can run faster when more of its internal registers are used. In E, registers around the DSPs in RTL let the logic run at 1,013 MHz, but Quartus built one DSP without its full register set, so that block needed 1.917 ns and capped the clock at 521.65 MHz. Generating the DSPs from the Native Fixed Point DSP IP with input and output registers (F) gave 834.72 MHz, and turning on the two pipeline registers too (G) gave 958.77 MHz, the fastest this block can run. In K the logic alone could run at 1,007 MHz, so the DSP block is the limit.

### RQ3: Symmetry

x-symmetry alone leaves 6 products; the DSP pre-adder that could add the pixels works only in 18×19 mode with two multipliers per block, so C was worse than B. Adding the pixels in ALMs (D) fits 6 products in 2 DSPs. With y-symmetry as well, 4 products remain, which is exactly one sum-of-four block. K checks the symmetry in simulation and reports an error for any other filter; version J (57.5 TOPS) is the best design for filters that are only x-symmetric.

### RQ4: FPGA vs. CPU and GPU (64 filters)

| Platform | Throughput (GOPS) | Power (W) | GOPS/W | GOPS/mm² |
|---|---:|---:|---:|---:|
| FPGA, version K × 4,510 (10 nm, projected) | 72,932 | 133.5 | 546 | 291.7 |
| CPU i7-11700, best version (14 nm, measured) | 55.48 | 65 (TDP) | 0.854 | 0.201 |
| GPU RTX 3070 (8 nm, measured kernel time) | 577.5 | 220 (TDP) | 2.63 | 1.47 |
| CPU scaled to 10 nm | 69.35 | 56.9 | 1.22 | 0.503 |

The FPGA works on 8-bit data and does four 9×9 products per DSP per cycle, while the given CPU and GPU codes store pixels as 32-bit floats or ints. Each FPGA copy takes a pixel every cycle with no instructions to fetch, and its DSP is busy in 99% of the cycles; the CPU and GPU codes reach only about 5% of their estimated peaks. Scaling the CPU to 10 nm narrows the gap only a little, so most of the difference is the architecture.

The FPGA number is optimistic. It assumes data always arrives, and it credits K with 17 operations per pixel although K does only 4 multiplications.

![Roofline](docs/figures/roofline_io.png)

*Fig. 6. (a) Roofline for 64 filters; the FPGA point is a projection. (b) Feeding all 4,510 copies would need 4.4–8.6 TB/s, about 170–335 DDR4-3200 channels.*

### RQ5: The CPU results

All CPU versions compute in 32-bit float. At -O3 the plain loops are fully unrolled into 9 multiplies and 9 adds per pixel, which can issue two per cycle. The "vectorized" version uses three `vdpps` per pixel, and a new `vdpps` can start only once every 4 cycles on this CPU (uops.info), so it needs at least 12 cycles per pixel against 9. Multithreading splits the work by filter, so with one filter 15 of 16 threads are idle and the program is slower than the single-thread build; with 64 filters it is 6.6× (plain) and 8.4× (vectorized) faster on 8 cores. Details and the OpenMP experiments are in `data/part2/`.

## 4. Limitations

- Full-chip numbers are projections from one module: same clock for all copies, data always on time, no routing congestion when the chip is full.
- K works only for filters symmetric in x and y (all filters of the course testbench are).
- Power comes from one gate-level run of one test image, scaled linearly with the clock.
- CPU and GPU power is the TDP, not a measurement, and GPU time excludes host–device copies.

## 5. Future work

- **Memory system.** Add a real input/output path (DDR or HBM) and find how many copies it can feed; with 64 filters sharing one input stream the needed bandwidth halves (operational intensity 8.50 → 16.74 ops/byte).
- **General filters at K's density.** Find a layout that keeps one DSP per copy for any 8-bit filter, e.g. by sharing line buffers and tables between neighbouring copies.
- **Filter-specific engines.** L and M show that, for fixed small coefficients, logic-only engines beat K (up to 83.0 TOPS). Partial reconfiguration could load such an engine per filter.
- **Fair CPU/GPU baselines.** Vectorize across pixels with 8-bit integer SIMD on the CPU and use 8-bit dot-product instructions on the GPU.
- **Hardware measurement.** Run several copies on a real Agilex 7 board to check the clock and power projections.

## 6. Reproduce

The projection needs only Python 3:

```
python3 analysis/projection.py
```

It recomputes copies, TOPS, power and GOPS/W of all 13 versions from `data/fpga/*.csv` and checks each against the report. The data files and formulas are described in [docs/data.md](docs/data.md).

To rebuild K: put `rtl/lab2.sv`, `ip/dsp_sum4_9x9_p2.ip` and `quartus/*` in one folder, add the course testbench `lab2_tb.sv` and its `tests/` folder (not included), open `lab2.qpf` in Quartus Prime Pro 23.2 (it regenerates the IP) and compile. In QuestaSim, `do sim/run_all_g.do` runs all 12 tests for any version that uses the `dsp_sum4_9x9_p2` IP; `sim/power_sim_6b.do` writes the VCD for the Power Analyzer. `cpu_gpu/part2_all.sh` runs every CPU/GPU measurement with the course's CPU/GPU code (not included).

## Repository layout

```
rtl/lab2.sv                 final design (version K)
rtl/versions/               versions A–J, L, M (see rtl/versions/README.md)
ip/                         Native Fixed Point DSP IP settings (sum-of-four 9x9)
quartus/                    project, settings and the 1 ns clock constraint
sim/                        QuestaSim scripts: all 12 tests, gate-level VCD for power
cpu_gpu/                    measurement scripts and raw output of the CPU/GPU runs
data/                       all measured and derived numbers (CSV)
analysis/projection.py      full-chip projection of every version
docs/                       figures and data notes
```
