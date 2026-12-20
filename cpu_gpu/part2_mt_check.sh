#!/bin/bash
# =============================================================================
# part2_mt_check.sh -- helper script, NOT part of the Lab 2 handout.
# Re-measures the two multithreaded CPU versions (-O3) to check whether the
# first run was noisy, and runs three small variations that explain the
# results (thread count, idle-thread wait policy):
#   A. default (16 threads), repeated 3 times
#   B. OMP_NUM_THREADS=8   (one thread per physical core)
#   C. N = 1 with OMP_NUM_THREADS=1 and with OMP_WAIT_POLICY=passive
# It also prints the inner loop of the multithreaded vectorized function as
# compiled by this machine's g++, to see whether r1_dp/r2_dp/r3_dp (shared
# variables) are stored to memory on every pixel.
# Run it after part2_all.sh, in the same folder:   bash part2_mt_check.sh
# Drafted with Claude (Anthropic, GenAI) on 2026-10-28; acknowledged in the report.
# =============================================================================

cd "$(dirname "$0")" || exit 1
[ -f conv_cpu_mt.cpp ] || { echo "Run part2_all.sh first (it creates conv_cpu_mt.cpp)"; exit 1; }
mkdir -p results

g++ -mavx -fopenmp conv_cpu_mt.cpp utils.cpp -o conv_cpu_mt_O3 -O3 || exit 1

# One line per run: label, then simple / vectorized runtime (ms) for each N
measure() {      # $1 = label, rest = filter counts; environment set by the caller
	label=$1; shift
	printf "%-28s" "$label"
	for n in "$@"; do
		./conv_cpu_mt_O3 hinton.pgm "$n" | awk -v n="$n" '
			/simple convolution/     { s = $(NF - 1) }
			/vectorized convolution/ { v = $(NF - 1) }
			END { printf "  N=%-2s basic %8.3f  vect %8.3f |", n, s, v }'
	done
	echo
}

{
	echo "Multithreaded -O3 runtimes in ms (load average now: $(cut -d' ' -f1-3 /proc/loadavg))"
	for i in 1 2 3; do measure "16 threads, run $i" 1 4 16 64; done
	OMP_NUM_THREADS=8 measure "8 threads"                 1 4 16 64
	OMP_NUM_THREADS=1 measure "1 thread (MT binary)"      1
	OMP_WAIT_POLICY=passive measure "16 thr, passive wait" 1 4
	echo
	echo "Inner loop of cpu_conv2d_vectorized_multithreaded (-O3, this machine's g++):"
	g++ -mavx -fopenmp -O3 -S conv_cpu_mt.cpp -o results/conv_cpu_mt-O3.s
	awk '/^_Z35cpu_conv2d_vectorized_multithreadedPfS_S_iii\._omp_fn\.0:/ {p = 1} p && /\.cfi_endproc/ {p = 0} p' \
		results/conv_cpu_mt-O3.s | grep -E "vdpps|vmovss|vaddss|^\.L"
	echo
	echo "Why g++ -O3 did not vectorize cpu_conv2d across output pixels (lines 42-59 of conv_cpu.cpp):"
	g++ -mavx -fopenmp -O3 -c conv_cpu.cpp -o /dev/null -fopt-info-vec-missed 2>&1 |
		grep -E "conv_cpu.cpp:(4[2-9]|5[0-9]):" | sort -u
} | tee results/mt_check.txt

echo
echo "Done. Send me results/mt_check.txt"
