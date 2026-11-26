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
> This was a three-person project. The code here is **my part**: the Round-Robin
> baseline, the homogeneous-VM LPT, the duration model and its GCP measurement
> campaign. My two teammates built a greedy scheduler and an LPT for heterogeneous
> VMs; their code is not included, but their results are summarised in
> [Whole project](#whole-project-three-approaches).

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

Each workload was run **alone** on a VM (one task per VM, so no contention) at 3
sizes, 3 times each: 27 measurements in total. The model was fitted with a linear
regression on logarithms.

| Workload | Sizes measured | Mean durations | a | b | R² |
|---|---|---|---|---|---|
| `cpu_task` | 4 M, 8 M, 16 M | 2.6 / 6.9 / 18.4 s | 1.225e-9 | 1.413 | 1.000 |
| `matrix_task` | 1500, 2000, 3000 | 4.8 / 11.4 / 38.4 s | 1.365e-9 | 3.005 | 1.000 |
| `memory_task` | 128, 256, 512 | 0.18 / 0.30 / 0.60 s | 0.00224 | 0.892 | 0.966 |

`matrix_task` has b ≈ 3, as expected for a naive n³ matrix product: doubling the
size multiplies the duration by 8.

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
one algorithm. There was no warm-up run, and compute time varied by less than 1.2 s
between runs. Raw data: [`runs/makespans.csv`](runs/makespans.csv).

The model predicted a 23 % gain; the measured gain is 17–19 %. It is accurate on the
VM that sets the makespan (±3 %), but pessimistic on VMs running several tasks: it
assumes a VM finishes at the *sum* of its task durations, while an `e2-medium` has
2 vCPUs and runs some tasks in parallel.

## Whole project: three approaches

Each team member tested one strategy against Round-Robin, in their own conditions.

| | Part 1 (teammate) | Part 2 (me) | Part 3 (teammate) |
|---|---|---|---|
| Algorithm | Greedy on measured CPU % | LPT, identical VMs | LPT, mixed VMs, RAM cap at 70 % |
| VMs | 3 × `e2-standard-2` | 3 × `e2-medium` | `e2-standard-2`, `e2-highcpu-4`, `e2-highmem-2` |
| Tasks | set A | set B (heavier) | set A |
| Protocol | warm-up + 5 runs, median | 3 runs, mean | warm-up + 5 runs, median |
| Compute makespan, RR → algorithm | 10.47 → 10.55 s | 48.98 → 39.60 s | 10.70 → 7.87 s |
| **Change vs RR (compute)** | **+0.8 %** | **−19.2 %** | **−26.4 %** |
| Change vs RR (wall clock) | +1.0 % | −17.2 % | −14.3 % |

![Comparison of the three approaches](docs/img/team_comparison.png)

The tasks, VMs and protocols differ between parts, so absolute times cannot be
compared across columns. The comparison that holds is each algorithm against the
Round-Robin measured in the same part.

What the three parts show together:

- **The criterion decides everything.** All tasks used 100–101 % CPU, so sorting by
  CPU % could not tell a 0.8 s task from a 7.1 s one, and the greedy did no better
  than Round-Robin. Estimated durations gave a 17–26 % gain.
- **The gain is largest with mixed VMs** (part 3), because Round-Robin also ignores
  machine capacity. The heterogeneous LPT came within 3.5 % of the model's exact
  optimum, and its makespan was predicted within 3 %.
- **Memory is a real constraint.** In part 1 on 4 GB VMs, one `memory_task` 2048 was
  killed for lack of RAM (exit code 137). In part 3, Round-Robin put 3.5 GB on a 4 GB
  VM, and one task failed in one run out of five.
- **A random allocation was competitive in part 3.** Its median compute time (7.26 s)
  beat the heterogeneous LPT (7.87 s), and the two ranges overlap. With 9 tasks and 3
  VMs there are few bad allocations. At this scale, LPT's advantage is consistency and
  predictability, not a proven speed-up over chance.

## Limits

- **Homogeneous VMs only.** My LPT ignores VM speed; mixed machine types need a
  speed-aware version (that was part 3).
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
