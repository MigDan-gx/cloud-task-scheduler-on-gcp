# Distributed Task Scheduling on GCP — Round-Robin vs LPT

Course project (ESILV, Cloud Optimization, 2026) on **Google Cloud Platform**.
Independent compute tasks have to be spread over several Compute Engine VMs. The
question is *which task runs on which VM* so that the whole batch finishes as early
as possible.

I replaced a hand-written allocation with two schedulers written in **Go**:

- **Round-Robin**: the baseline. Task *i* goes to VM *i mod m*.
- **LPT (Longest Processing Time first)**: estimates each task's duration, sorts the
  tasks longest first, and gives each one to the least-loaded VM.

**Result on GCP (3 runs each): LPT 48.9 s vs Round-Robin 59.0 s, 17.2 % faster.**
On compute time alone (SSH overhead removed) the gain is 19.2 %.

![Measured makespan](docs/img/makespan_measured.png)

> **Status:** done and presented (November 2026).
> This was a three-person project. This repository holds **my part**: the
> Round-Robin baseline, the homogeneous-VM LPT, the duration model and the GCP
> measurement campaign. My two teammates built a simple greedy scheduler and an
> LPT for heterogeneous VMs; their code is not included here.

## Architecture

The scheduler **decides**, the orchestrator **executes**. The scheduler only writes
a CSV; it never opens an SSH connection. Both schedulers write the same format
(`task_id,workload,size,vm`), so the execution layer works unchanged with either one.

```mermaid
flowchart LR
    T[data/tasks.csv<br/>what to run] --> S
    M[data/machines.csv<br/>available VMs] --> S
    P[data/profiles.csv<br/>duration model] -.->|LPT only| S
    S[Scheduler Go<br/>round_robin / lpt] --> A[data/allocation_*.csv]
    A --> V[validate_allocation.sh]
    V --> O[run_all.sh<br/>one gcloud ssh per task,<br/>all in parallel]
    O --> VM1[cloudopt-vm1]
    O --> VM2[cloudopt-vm2]
    O --> VM3[cloudopt-vm3]
    VM1 & VM2 & VM3 --> R[results/T*.out<br/>JSON with runtime_s]
```

| Component | Role |
|---|---|
| 3 × `e2-medium` VMs (2 vCPU, 4 GB), `europe-west9-a`, internal IPs only | Identical workers |
| `workloads/` | 4 Go workloads with different resource profiles: CPU (prime test), matrix multiplication (n³), memory, sort. Each prints one JSON line with `runtime_s` |
| `scheduler/round_robin.go` | Baseline scheduler |
| `scheduler/lpt.go` | LPT scheduler, plus a side-by-side metrics report (LPT vs RR) |
| `scripts/run_all.sh`, `run_task.sh` | Orchestrator: one background `gcloud compute ssh` per task, one global `wait`, failed tasks counted |
| `scripts/validate_allocation.sh` | Checks an allocation before spending VM time (header, every task exactly once, known VMs) |
| `scripts/calibrate_profiles.py` | Fits the duration model on measurements |
| `tests/` | Scheduler tests, no VM needed |

## How LPT works

1. Estimate each task's duration with **duration = a × size^b** (one `(a, b)` pair per workload).
2. Sort tasks from longest to shortest.
3. Give each task to the VM with the lowest estimated load at that moment.

Same idea as filling buckets with stones of different sizes: big stones first, sand
last, and the buckets end up at almost the same level.

Graham (1969) proves LPT is never more than (4/3 − 1/(3m)) times the optimal
makespan: at most 22 % above optimal with 3 VMs. It is not always optimal (durations
3, 3, 2, 2, 2 on 2 VMs: LPT gives 7, optimal is 6; this case is test L2).

Full explanation and metric glossary, in French: [`docs/LPT.md`](docs/LPT.md).

## Duration model (calibration)

Each workload was run **alone** on a VM at 3 sizes, 3 times each (9 measurements per
workload). The model was fitted with a linear regression on logarithms.

| Workload | a | b | R² | Reading |
|---|---|---|---|---|
| `cpu_task` | 1.225e-9 | 1.413 | 1.000 | slightly faster than linear |
| `matrix_task` | 1.365e-9 | 3.005 | 1.000 | exactly n³ (naive matrix product) |
| `memory_task` | 0.00224 | 0.892 | 0.966 | near-linear, noisier |

**Why the tasks were made heavier.** The first task set ran in under 1 s, while
opening one SSH connection costs about 2.9 s. Comparing RR and LPT on those tasks
would have measured SSH, not the algorithms. The tasks were scaled up (up to ~38 s)
and the model was recalibrated on that new range: extrapolating had underestimated
`matrix_task` at size 3000 (28 s predicted, ~38 s measured).

## Results

### Estimated allocation (model, before execution)

![Estimated load per VM](docs/img/load_per_vm.png)

Round-Robin balances the **number** of tasks (3/3/3) but not the **load**: it puts
the largest task (T6, `matrix_task` 3000, ~38 s) on vm3 with two others. LPT places
T6 alone and fills the other VMs with the rest (1/5/3 tasks).

| Metric (estimated) | LPT | Round-Robin |
|---|---|---|
| Makespan | **38.4 s** | 50.0 s |
| Imbalance (max − min load) | 11.7 s | 30.6 s |
| Mean utilisation W / (m × Cmax) | 0.82 | 0.63 |
| Gap to lower bound max(W/m, p_max) | **0 %** | 30 % |

LPT reaches the lower bound, so it is **optimal on this task set**: its makespan
equals the duration of the largest task.

### Measured on GCP (3 alternating runs each)

| Run | Makespan | Pure compute | Overhead |
|---|---|---|---|
| rr_1 | 61.33 s | 49.65 s | 11.68 s |
| lpt_1 | 48.98 s | 39.39 s | 9.59 s |
| rr_2 | 58.51 s | 48.48 s | 10.02 s |
| lpt_2 | 48.45 s | 39.99 s | 8.46 s |
| rr_3 | 57.21 s | 48.81 s | 8.39 s |
| lpt_3 | 49.15 s | 39.41 s | 9.74 s |
| **Mean LPT** | **48.86 s** | 39.60 s | 9.26 s |
| **Mean RR** | **59.02 s** | 48.98 s | 10.03 s |

- *Makespan*: total `run_all.sh` time, from launch to the end of the last task.
- *Pure compute*: the longest `runtime_s` in the task outputs.
- *Overhead*: SSH connections (9 `gcloud` calls in parallel from Cloud Shell),
  process start-up and output collection, about 9–10 s for both algorithms.

Runs were **alternated** (RR, LPT, RR, …) so that drift on the VMs could not favour
one algorithm. Raw data: [`runs/makespans.csv`](runs/makespans.csv).

The model predicted a 23 % gain; the measured gain is 17–19 %. It is accurate on the
VM that sets the makespan (±3 %), but pessimistic on VMs running several tasks: it
assumes a VM finishes at the *sum* of its task durations, while an `e2-medium` has
2 vCPUs and runs some tasks in parallel.

## Limits

- **Homogeneous VMs only.** LPT ignores VM speed; mixed machine types need a
  speed-aware version (that was a teammate's part).
- **Time is the only objective.** No RAM constraint (several `memory_task` can land
  on the same 4 GB VM), no cost, no contention model.
- **Only as good as the estimates.** A wrong exponent for `matrix_task` would break
  the ordering, hence the calibration.
- **Small experiment.** 9 tasks, 3 runs per algorithm, one VM type. The overhead
  depends on the machine that launches the SSH connections.

Next steps that follow from these measurements: a VM finish-time model that accounts
for parallelism (`max(longest task, load / effective parallelism)`), a RAM constraint,
and a cost objective with VMs of different types and prices.

## Infrastructure incident

Midway through, `cloudopt-vm2` refused to start on every attempt:
`e2-medium` was temporarily unavailable in `europe-west9-b` (a zone capacity
shortage, not a configuration error). `gcloud compute instances move` no longer
exists, so the 3 VMs were rebuilt in `europe-west9-a` from a **machine image**,
keeping the same machine type and all three VMs in one zone.

## Run it

Requirements: Go ≥ 1.21, bash, Python 3 (calibration only), and the `gcloud` CLI
with 3 VMs for the distributed run.

```bash
# Build
mkdir -p bin
go build -o bin/round_robin_scheduler scheduler/round_robin.go
go build -o bin/lpt_scheduler scheduler/lpt.go

# Tests (no VM needed)
./tests/run_tests.sh        # Round-Robin: cases A–E, determinism, order sensitivity
./tests/run_tests_lpt.sh    # LPT: L1–L6, including Graham's worst case

# Generate both allocations (+ estimated metrics)
./bin/round_robin_scheduler data/tasks.csv data/machines.csv data/allocation_rr.csv
./bin/lpt_scheduler data/tasks.csv data/machines.csv data/profiles.csv \
                    data/allocation_lpt.csv results/lpt_metrics.csv
./scripts/validate_allocation.sh data/tasks.csv data/machines.csv data/allocation_lpt.csv

# Distributed run on GCP (workload binaries in ~/bin on each VM)
export ZONE=europe-west9-a
time ./scripts/run_all.sh data/allocation_lpt.csv
```

Recalibrate the model from your own measurements (`workload,size,seconds`):

```bash
python3 scripts/calibrate_profiles.py data/benchmarks.csv data/profiles.csv
```

Stop the VMs after a session: `gcloud compute instances stop <name> --zone <zone>`.

## Repository layout

```
scheduler/   round_robin.go, lpt.go
workloads/   cpu_task.go, matrix_task.go, memory_task.go, sort_task.go
scripts/     run_all.sh, run_task.sh, validate_allocation.sh, calibrate_profiles.py
tests/       run_tests.sh, run_tests_lpt.sh
data/        tasks, machines, calibrated profiles, generated allocations
results/     lpt_metrics.csv (estimated metrics, LPT and RR)
runs/        makespans.csv (the 6 measured runs)
docs/        LPT.md (concept and metrics, in French), figures
```

## Skills

Google Cloud (Compute Engine, `gcloud`, machine images, zones and capacity) ·
Go (standard library only) · Bash orchestration (parallel SSH, exit-code handling) ·
scheduling heuristics (P||Cmax, LPT, Graham bound) · performance modelling and
calibration · experimental method (alternated runs, overhead separation).

---
Daniel Fosso, ESILV A4, Cloud Computing & Cybersecurity track.
