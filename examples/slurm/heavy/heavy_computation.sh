#!/bin/bash
#SBATCH --job-name=heavy_compute
#SBATCH --output=heavy_compute_%j.out
#SBATCH --error=heavy_compute_%j.err
#SBATCH --partition=compute
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=32
#SBATCH --mem=128G
#SBATCH --time=12:00:00

set -euo pipefail

echo "======================================"
echo "Starting computational workload"
echo "Job ID: ${SLURM_JOB_ID:-interactive}"
echo "Node: $(hostname)"
echo "CPUs: ${SLURM_CPUS_PER_TASK:-32}"
echo "Start: $(date)"
echo "======================================"

module purge
module load Python/3

# Avoid oversubscribing CPUs. NumPy should use a threaded BLAS
# implementation (such as MKL or OpenBLAS) for parallel matrix products.
export OMP_NUM_THREADS="${SLURM_CPUS_PER_TASK:-32}"
export MKL_NUM_THREADS="${SLURM_CPUS_PER_TASK:-32}"
export OPENBLAS_NUM_THREADS="${SLURM_CPUS_PER_TASK:-32}"
export NUMEXPR_NUM_THREADS="${SLURM_CPUS_PER_TASK:-32}"

python3 - <<'PY'
import os
import time
import numpy as np

# Approx. 1.15 GB per float64 matrix at N=12,000.
# Three or more simultaneous matrices can require several GB.
N = 12000
ITERATIONS = 100

print(f"Matrix size: {N} x {N}", flush=True)
print(f"Iterations: {ITERATIONS}", flush=True)
print(f"Configured threads: {os.environ.get('OMP_NUM_THREADS')}", flush=True)

rng = np.random.default_rng(42)
A = rng.random((N, N), dtype=np.float64)
B = rng.random((N, N), dtype=np.float64)

start = time.time()

for i in range(ITERATIONS):
    # Dense FP64 matrix multiplication: the main compute-intensive operation.
    C = A @ B
    checksum = float(np.sum(C, dtype=np.float64))

    print(
        f"Iteration {i + 1}/{ITERATIONS} | "
        f"Checksum: {checksum:.6e} | "
        f"Elapsed: {time.time() - start:.2f}s",
        flush=True,
    )

    # Update matrices in place to limit additional memory allocations.
    np.sin(A + 1.0e-8 * C, out=A)
    np.cos(B + 1.0e-8 * C, out=B)

    del C

print(f"Total execution time: {time.time() - start:.2f}s", flush=True)
print("Computational workload completed.", flush=True)
PY

echo "End: $(date)"
echo "Job completed"
