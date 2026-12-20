#!/bin/bash
# =============================================================================
# part2_all.sh -- helper script, NOT part of the Lab 2 handout.
# Runs every Part II measurement for Table 2 with the handout's own commands
#   g++ -mavx -fopenmp conv_cpu.cpp utils.cpp -o conv_cpu [-O2 | -O3]
#   ./run_cpu.sh 1 4 16 64
#   nvcc conv_gpu.cu utils.cpp -o conv_gpu ; ./run_gpu.sh 1 4 16 64
# and saves everything that is printed in results/.
# The multithreaded build uses conv_cpu_mt.cpp, a copy of conv_cpu.cpp in which
# the two calls in main() are replaced exactly as the handout describes
# (conv_cpu.cpp itself is not changed).
#
# Usage (on ug51-ug80 only, inside the unzipped lab2_cpu_gpu folder):
#   bash part2_all.sh
#
# Drafted with Claude (Anthropic, GenAI) on 2026-10-28; acknowledged in the report.
# =============================================================================

FILTERS="1 4 16 64"

cd "$(dirname "$0")" || exit 1
mkdir -p out_cpu out_gpu results

# -----------------------------------------------------------------------------
# 0. Machine information (for the report's setup paragraph). A high load
#    average means other users are running jobs and the timings will be noisy.
# -----------------------------------------------------------------------------
{
	echo "host: $(hostname)    date: $(date)"
	lscpu | grep -E "Model name|^CPU\(s\)|Thread\(s\) per core|Core\(s\) per socket|Socket\(s\)|max MHz"
	command -v nvidia-smi >/dev/null && nvidia-smi --query-gpu=name,driver_version,power.limit,clocks.max.sm --format=csv
	g++ --version | head -1
	command -v nvcc >/dev/null && nvcc --version | tail -1
	echo "load average (1, 5, 15 min): $(cut -d' ' -f1-3 /proc/loadavg)"
	echo "OpenMP threads: ${OMP_NUM_THREADS:-not set -> all $(nproc) hardware threads}"
} | tee results/machine.txt

# -----------------------------------------------------------------------------
# 1. Multithreaded source: the two calls in main() replaced (handout section 5.1)
# -----------------------------------------------------------------------------
sed -e 's/\bcpu_conv2d(host_input_image/cpu_conv2d_multithreaded(host_input_image/' \
    -e 's/\bcpu_conv2d_vectorized(host_input_image/cpu_conv2d_vectorized_multithreaded(host_input_image/' \
    conv_cpu.cpp > conv_cpu_mt.cpp
if [ "$(grep -c 'cpu_conv2d_multithreaded(host_input_image' conv_cpu_mt.cpp)" != 1 ] ||
   [ "$(grep -c 'cpu_conv2d_vectorized_multithreaded(host_input_image' conv_cpu_mt.cpp)" != 1 ]; then
	echo "ERROR: could not make conv_cpu_mt.cpp (main() looks different from the handout version)"
	exit 1
fi

# -----------------------------------------------------------------------------
# 2. CPU: build with the handout command, run run_cpu.sh, keep the output
# -----------------------------------------------------------------------------
build_cpu() {    # $1 = source file, $2 = optimisation flag ("" = no optimisation)
	rm -f conv_cpu
	echo "g++ -mavx -fopenmp $1 utils.cpp -o conv_cpu $2"
	g++ -mavx -fopenmp "$1" utils.cpp -o conv_cpu $2
	if [ ! -x conv_cpu ]; then
		echo "ERROR: compile failed for $1 $2 (only ug51-ug80 have the CUDA headers utils.cpp needs)"
		exit 1
	fi
}

run_cpu() {      # $1 = tag used in the result file names
	echo "=== CPU $1 ==="
	./run_cpu.sh $FILTERS | tee "results/cpu_$1.txt"
	md5sum out_cpu/simple_*.pgm out_cpu/vectorized_*.pgm > "results/md5_cpu_$1.txt"
}

build_cpu conv_cpu.cpp    "";     run_cpu noopt_1t
build_cpu conv_cpu.cpp    "-O2";  run_cpu O2_1t
build_cpu conv_cpu.cpp    "-O3";  run_cpu O3_1t
build_cpu conv_cpu_mt.cpp "-O3";  run_cpu O3_mt

# -----------------------------------------------------------------------------
# 3. GPU: handout commands
# -----------------------------------------------------------------------------
if command -v nvcc >/dev/null; then
	rm -f conv_gpu
	echo "nvcc conv_gpu.cu utils.cpp -o conv_gpu"
	nvcc conv_gpu.cu utils.cpp -o conv_gpu
	echo "=== GPU ==="
	./run_gpu.sh $FILTERS | tee results/gpu.txt
else
	echo "WARNING: nvcc not found -> GPU skipped (use one of ug51-ug80)"
	: > results/gpu.txt
fi

# -----------------------------------------------------------------------------
# 4. Sanity check: the multithreaded outputs (last run = 64 filters) must be
#    the same images as the single-thread O3 outputs.
# -----------------------------------------------------------------------------
if diff -q <(awk '{print $1}' results/md5_cpu_O3_1t.txt) <(awk '{print $1}' results/md5_cpu_O3_mt.txt) >/dev/null; then
	echo "Check: multithreaded output images are identical to the single-thread ones" | tee results/check.txt
else
	echo "Check: WARNING - multithreaded output images differ from the single-thread ones" | tee results/check.txt
fi

# -----------------------------------------------------------------------------
# 5. Evidence for the report's "why" comments: what the compiler made of the two
#    single-thread functions at each optimisation level (assembly instruction
#    counts). ss = scalar (1 float), ps = packed SIMD (8 floats with AVX),
#    vdpps = the hand-written dot product, call dot3 = dot3 not inlined,
#    stack loads = values kept in memory instead of registers.
# -----------------------------------------------------------------------------
{
	echo
	echo "Assembly summary (instruction counts inside each function)"
	for opt in "" "-O2" "-O3"; do
		g++ -mavx -fopenmp $opt -S conv_cpu.cpp -o results/conv_cpu${opt:-_noopt}.s
		for fn in _Z10cpu_conv2dPfS_S_iii _Z21cpu_conv2d_vectorizedPfS_S_iii; do
			awk -v f="$fn" '$0 ~ "^" f ":" {p = 1} p && /\.cfi_endproc/ {p = 0} p' results/conv_cpu${opt:-_noopt}.s > results/fn.s
			printf "%-6s %-24s vmulss=%-2s vaddss=%-2s vmulps=%-2s vaddps=%-2s vdpps=%-2s call_dot3=%-2s stack_loads=%s\n" \
				"${opt:-noopt}" "$(echo $fn | sed 's/_Z[0-9]*//; s/PfS_S_iii//')" \
				"$(grep -c vmulss results/fn.s)" "$(grep -c vaddss results/fn.s)" \
				"$(grep -c vmulps results/fn.s)" "$(grep -c vaddps results/fn.s)" \
				"$(grep -c vdpps results/fn.s)" "$(grep -c 'call.*dot3' results/fn.s)" \
				"$(grep -cE 'mov[a-z]*[[:space:]]+-[0-9]+\(%rbp\)' results/fn.s)"
		done
	done
	rm -f results/fn.s
} | tee results/asm_summary.txt

# -----------------------------------------------------------------------------
# 6. Table 2 (runtime in ms) and throughput in GOPS = N x 512 x 512 x 17 / runtime
# -----------------------------------------------------------------------------
row() {          # $1 = row label, $2 = result file, $3 = simple | vectorized | gpu
	awk -v lab="$1" -v kind="$3" -v list="$FILTERS" '
		(kind == "gpu"        && /^Runtime for/)            ||
		(kind == "simple"     && /simple convolution/)      ||
		(kind == "vectorized" && /vectorized convolution/) {
			for (i = 1; i <= NF; i++) if ($i == "for") n = $(i + 1)
			t[n] = $(NF - 1)
		}
		END {
			k = split(list, N, " ")
			printf "%-36s", lab
			for (j = 1; j <= k; j++) printf " %10s", (N[j] in t) ? t[N[j]] : "-"
			printf "  |"
			for (j = 1; j <= k; j++) printf " %9s", (N[j] in t) ? sprintf("%.2f", N[j] * 512 * 512 * 17 / (t[N[j]] * 1e6)) : "-"
			printf "\n"
		}' "$2"
}

{
	echo
	printf "%-36s %10s %10s %10s %10s  | %9s %9s %9s %9s\n" "Runtime (ms) | GOPS" "N=1" "N=4" "N=16" "N=64" "N=1" "N=4" "N=16" "N=64"
	row "GPU"                                results/gpu.txt          gpu
	row "CPU (basic - no opt - 1 thread)"     results/cpu_noopt_1t.txt simple
	row "CPU (vectorized - no opt - 1 thread)" results/cpu_noopt_1t.txt vectorized
	row "CPU (basic - O2 - 1 thread)"         results/cpu_O2_1t.txt    simple
	row "CPU (vectorized - O2 - 1 thread)"    results/cpu_O2_1t.txt    vectorized
	row "CPU (basic - O3 - 1 thread)"         results/cpu_O3_1t.txt    simple
	row "CPU (vectorized - O3 - 1 thread)"    results/cpu_O3_1t.txt    vectorized
	row "CPU (basic - O3 - multi-thread)"     results/cpu_O3_mt.txt    simple
	row "CPU (vectorized - O3 - multi-thread)" results/cpu_O3_mt.txt   vectorized
} | tee results/table2.txt

echo
echo "Done. Send me results/table2.txt, results/machine.txt, results/check.txt and results/asm_summary.txt"
