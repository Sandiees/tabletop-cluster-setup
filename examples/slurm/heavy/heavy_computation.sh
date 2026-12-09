#!/bin/bash
#SBATCH --job-name=pi_cpu_test
#SBATCH --output=pi_cpu_test_%j.out
#SBATCH --error=pi_cpu_test_%j.err
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=1G
#SBATCH --time=00:15:00

set -euo pipefail

echo "======================================"
echo "Raspberry Pi CPU workload"
echo "Job ID: ${SLURM_JOB_ID:-interactive}"
echo "Node: $(hostname)"
echo "CPUs: ${SLURM_CPUS_PER_TASK:-4}"
echo "Start: $(date)"
echo "======================================"

# Compile on the compute node so the executable matches its CPU.
WORKDIR="${SLURM_TMPDIR:-${TMPDIR:-/tmp}}"
SOURCE="${WORKDIR}/pi_cpu_test_${SLURM_JOB_ID:-$$}.c"
EXE="${WORKDIR}/pi_cpu_test_${SLURM_JOB_ID:-$$}"

cat > "$SOURCE" <<'C_SOURCE'
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <omp.h>

#define N 768
#define ITERATIONS 12

static double A[N][N];
static double B[N][N];
static double C[N][N];

int main(void) {
    // Deterministic initialization.
    for (int i = 0; i < N; ++i) {
        for (int j = 0; j < N; ++j) {
            A[i][j] = (double)((i * 17 + j * 13) % 101) / 101.0;
            B[i][j] = (double)((i * 11 + j * 19) % 97) / 97.0;
        }
    }

    printf("Matrix size: %d x %d; iterations: %d\n", N, N, ITERATIONS);
#ifdef _OPENMP
    printf("OpenMP threads: %d\n", omp_get_max_threads());
#else
    printf("OpenMP unavailable; running single-threaded\n");
#endif
    fflush(stdout);

    clock_t start = clock();
    double checksum = 0.0;

    for (int iter = 0; iter < ITERATIONS; ++iter) {
        double iteration_sum = 0.0;

        #pragma omp parallel for schedule(static) reduction(+:iteration_sum)
        for (int i = 0; i < N; ++i) {
            for (int k = 0; k < N; ++k) {
                const double aik = A[i][k];
                for (int j = 0; j < N; ++j) {
                    C[i][j] += aik * B[k][j];
                }
            }
            for (int j = 0; j < N; ++j) {
                iteration_sum += C[i][j];
            }
        }

        checksum += iteration_sum;

        // Change inputs so each iteration performs fresh useful work.
        #pragma omp parallel for schedule(static)
        for (int i = 0; i < N; ++i) {
            for (int j = 0; j < N; ++j) {
                A[i][j] = A[i][j] * 0.999 + C[i][j] * 1.0e-8;
                B[i][j] = B[i][j] * 0.999 + C[j][i] * 1.0e-8;
                C[i][j] = 0.0;
            }
        }

        printf("Iteration %d/%d complete; checksum = %.8e\n",
               iter + 1, ITERATIONS, checksum);
        fflush(stdout);
    }

    printf("CPU time: %.2f seconds\n",
           (double)(clock() - start) / CLOCKS_PER_SEC);
    printf("Final checksum: %.12e\n", checksum);
    return 0;
}
C_SOURCE

# Prefer OpenMP for the allocated cores; fall back to a portable serial build.
if gcc -O3 -march=native -fopenmp "$SOURCE" -o "$EXE" 2>/dev/null; then
    echo "Compiled with OpenMP."
else
    echo "OpenMP compiler support not found; compiling serial version."
    gcc -O3 -march=native "$SOURCE" -o "$EXE"
fi

export OMP_NUM_THREADS="${SLURM_CPUS_PER_TASK:-4}"
export OMP_PROC_BIND=close
export OMP_PLACES=cores

echo "Running workload..."
"$EXE"

echo "End: $(date)"
echo "Job completed."