// TD4+ : ordonnanceur LPT (Longest Processing Time first) pour VM HOMOGÈNES.
// Bibliothèque standard Go uniquement.
//
// Build : go build -o bin/lpt_scheduler scheduler/lpt.go
//
//	Run   : ./bin/lpt_scheduler data/tasks.csv data/machines.csv data/profiles.csv \
//	                            data/allocation_lpt.csv [results/lpt_metrics.csv]
//
// Principe : durée estimée d'une tâche = a * size^b (a et b par workload, profiles.csv).
// LPT : trier les tâches par durée estimée décroissante, puis donner chaque tâche
// à la VM la moins chargée à cet instant.
package main

import (
	"encoding/csv"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
)

type task struct {
	id, workload, size string
	est                float64 // durée estimée (secondes)
}

type profile struct{ a, b float64 }

// ---------- Lecture des fichiers ----------

func readCSV(path string, expectedHeader []string) ([][]string, error) {
	file, err := os.Open(path)
	if err != nil {
		return nil, fmt.Errorf("open %s: %w", path, err)
	}
	defer file.Close()
	records, err := csv.NewReader(file).ReadAll()
	if err != nil {
		return nil, fmt.Errorf("read %s: %w", path, err)
	}
	if len(records) == 0 {
		return nil, fmt.Errorf("%s is empty", path)
	}
	if len(records[0]) != len(expectedHeader) {
		return nil, fmt.Errorf("%s: expected columns %s", path, strings.Join(expectedHeader, ","))
	}
	for i, name := range expectedHeader {
		if strings.TrimSpace(records[0][i]) != name {
			return nil, fmt.Errorf("%s: column %d must be %q", path, i+1, name)
		}
	}
	return records[1:], nil
}

func parseMachines(rows [][]string) ([]string, error) {
	if len(rows) == 0 {
		return nil, fmt.Errorf("no VMs available: machines.csv must contain at least one VM")
	}
	seen := map[string]bool{}
	vms := make([]string, 0, len(rows))
	for i, r := range rows {
		vm := strings.TrimSpace(r[0])
		if vm == "" || seen[vm] {
			return nil, fmt.Errorf("invalid or duplicated VM in machines.csv, data row %d", i+1)
		}
		seen[vm] = true
		vms = append(vms, vm)
	}
	return vms, nil
}

func parseProfiles(rows [][]string) (map[string]profile, error) {
	p := map[string]profile{}
	for i, r := range rows {
		w := strings.TrimSpace(r[0])
		a, errA := strconv.ParseFloat(strings.TrimSpace(r[1]), 64)
		b, errB := strconv.ParseFloat(strings.TrimSpace(r[2]), 64)
		if w == "" || errA != nil || errB != nil || a <= 0 || b <= 0 {
			return nil, fmt.Errorf("invalid profile in profiles.csv, data row %d (a>0 and b>0 required)", i+1)
		}
		if _, dup := p[w]; dup {
			return nil, fmt.Errorf("duplicate workload %q in profiles.csv", w)
		}
		p[w] = profile{a, b}
	}
	return p, nil
}

func parseTasks(rows [][]string, profiles map[string]profile) ([]task, error) {
	seen := map[string]bool{}
	tasks := make([]task, 0, len(rows))
	for i, r := range rows {
		id, w, size := strings.TrimSpace(r[0]), strings.TrimSpace(r[1]), strings.TrimSpace(r[2])
		if id == "" || w == "" || size == "" {
			return nil, fmt.Errorf("missing task field in tasks.csv, data row %d", i+1)
		}
		if seen[id] {
			return nil, fmt.Errorf("duplicate task ID %q", id)
		}
		seen[id] = true
		s, err := strconv.ParseFloat(size, 64)
		if err != nil || s <= 0 {
			return nil, fmt.Errorf("invalid size %q for task %s (positive number required)", size, id)
		}
		pr, ok := profiles[w]
		if !ok {
			return nil, fmt.Errorf("task %s: workload %q has no entry in profiles.csv", id, w)
		}
		tasks = append(tasks, task{id, w, size, pr.a * math.Pow(s, pr.b)})
	}
	return tasks, nil
}

// ---------- Algorithmes ----------

// roundRobin : tâche i -> VM i % m (pour comparer avec la baseline).
func roundRobin(tasks []task, m int) []int {
	assign := make([]int, len(tasks))
	for i := range tasks {
		assign[i] = i % m
	}
	return assign
}

// lpt : tri décroissant (stable : égalité -> ordre du fichier), puis VM la moins chargée
// (égalité -> VM la plus haute dans machines.csv). Résultat déterministe.
func lpt(tasks []task, m int) []int {
	order := make([]int, len(tasks))
	for i := range order {
		order[i] = i
	}
	sort.SliceStable(order, func(x, y int) bool { return tasks[order[x]].est > tasks[order[y]].est })

	load := make([]float64, m)
	assign := make([]int, len(tasks))
	for _, t := range order {
		best := 0
		for v := 1; v < m; v++ {
			if load[v] < load[best] { // strict : garde le plus petit indice en cas d'égalité
				best = v
			}
		}
		assign[t] = best
		load[best] += tasks[t].est
	}
	return assign
}

// ---------- Métriques ----------

type metrics struct {
	name                                         string
	loads                                        []float64
	counts                                       []int
	makespan, mean, minLoad, imbalance, ratio    float64
	stddev, cv, utilization, speedup, lowerBound float64
	gapLB                                        float64
}

func computeMetrics(name string, tasks []task, assign []int, m int) metrics {
	mt := metrics{name: name, loads: make([]float64, m), counts: make([]int, m)}
	total, pmax := 0.0, 0.0
	for i, t := range tasks {
		mt.loads[assign[i]] += t.est
		mt.counts[assign[i]]++
		total += t.est
		pmax = math.Max(pmax, t.est)
	}
	mt.mean = total / float64(m)
	mt.minLoad = math.Inf(1)
	for _, l := range mt.loads {
		mt.makespan = math.Max(mt.makespan, l)
		mt.minLoad = math.Min(mt.minLoad, l)
		mt.stddev += (l - mt.mean) * (l - mt.mean)
	}
	mt.stddev = math.Sqrt(mt.stddev / float64(m))
	mt.imbalance = mt.makespan - mt.minLoad
	mt.ratio = mt.makespan / mt.mean
	if mt.mean > 0 {
		mt.cv = mt.stddev / mt.mean
	}
	mt.utilization = total / (float64(m) * mt.makespan)
	mt.speedup = total / mt.makespan
	mt.lowerBound = math.Max(mt.mean, pmax)
	mt.gapLB = mt.makespan/mt.lowerBound - 1
	return mt
}

// ---------- Sorties ----------

func writeCSVAtomic(path string, header []string, rows [][]string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
		return fmt.Errorf("create output directory: %w", err)
	}
	tmp, err := os.CreateTemp(filepath.Dir(path), ".out-*")
	if err != nil {
		return fmt.Errorf("create output: %w", err)
	}
	name := tmp.Name()
	defer os.Remove(name)
	w := csv.NewWriter(tmp)
	err = w.Write(header)
	if err == nil {
		err = w.WriteAll(rows)
	}
	w.Flush()
	if err == nil {
		err = w.Error()
	}
	if cerr := tmp.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		return fmt.Errorf("write output: %w", err)
	}
	if err = os.Chmod(name, 0644); err != nil {
		return fmt.Errorf("chmod output: %w", err)
	}
	return os.Rename(name, path)
}

func f(x float64) string { return strconv.FormatFloat(x, 'f', 4, 64) }

func printReport(tasks []task, vms []string, a, rr metrics, assign []int) {
	m := len(vms)
	fmt.Println("=== Durées estimées et affectation LPT (ordre du fichier tasks.csv) ===")
	for i, t := range tasks {
		fmt.Printf("  %-6s %-12s size=%-9s est=%10.4f s  -> %s\n", t.id, t.workload, t.size, t.est, vms[assign[i]])
	}
	fmt.Println("\n=== Charge estimée par VM (LPT | Round-Robin) ===")
	for v := 0; v < m; v++ {
		fmt.Printf("  %-14s LPT: %2d tâches, %10.4f s | RR: %2d tâches, %10.4f s\n",
			vms[v], a.counts[v], a.loads[v], rr.counts[v], rr.loads[v])
	}
	fmt.Println("\n=== Métriques (estimées par le modèle, pas mesurées) ===")
	fmt.Printf("  %-34s %14s %14s\n", "", "LPT", "Round-Robin")
	row := func(label string, x, y float64) { fmt.Printf("  %-34s %14s %14s\n", label, f(x), f(y)) }
	row("Makespan estimé Cmax (s)", a.makespan, rr.makespan)
	row("Charge moyenne par VM (s)", a.mean, rr.mean)
	row("Charge minimale (s)", a.minLoad, rr.minLoad)
	row("Déséquilibre Cmax - min (s)", a.imbalance, rr.imbalance)
	row("Ratio Cmax / moyenne (>= 1)", a.ratio, rr.ratio)
	row("Écart-type des charges (s)", a.stddev, rr.stddev)
	row("Coefficient de variation", a.cv, rr.cv)
	row("Utilisation moyenne W/(m*Cmax)", a.utilization, rr.utilization)
	row("Accélération W/Cmax (vs 1 VM)", a.speedup, rr.speedup)
	row("Borne inférieure max(W/m, pmax) (s)", a.lowerBound, rr.lowerBound)
	row("Écart à la borne (Cmax/borne - 1)", a.gapLB, rr.gapLB)
	fmt.Printf("  %-34s %14s\n", "Garantie de Graham 4/3 - 1/(3m)", f(4.0/3.0-1.0/(3.0*float64(m))))
	gain := 0.0
	if rr.makespan > 0 {
		gain = (rr.makespan - a.makespan) / rr.makespan * 100
	}
	fmt.Printf("\nLPT makespan estimé : %s s | RR makespan estimé : %s s | gain LPT vs RR : %.2f %%\n",
		f(a.makespan), f(rr.makespan), gain)
}

func run(args []string) error {
	if len(args) != 4 && len(args) != 5 {
		return fmt.Errorf("usage: lpt_scheduler <tasks.csv> <machines.csv> <profiles.csv> <allocation.csv> [metrics.csv]")
	}
	profRows, err := readCSV(args[2], []string{"workload", "a", "b"})
	if err != nil {
		return err
	}
	profiles, err := parseProfiles(profRows)
	if err != nil {
		return err
	}
	taskRows, err := readCSV(args[0], []string{"task_id", "workload", "size"})
	if err != nil {
		return err
	}
	tasks, err := parseTasks(taskRows, profiles)
	if err != nil {
		return err
	}
	machRows, err := readCSV(args[1], []string{"vm"})
	if err != nil {
		return err
	}
	vms, err := parseMachines(machRows)
	if err != nil {
		return err
	}

	m := len(vms)
	assign := lpt(tasks, m)
	ml := computeMetrics("lpt", tasks, assign, m)
	mr := computeMetrics("round_robin", tasks, roundRobin(tasks, m), m)

	out := make([][]string, len(tasks))
	for i, t := range tasks {
		out[i] = []string{t.id, t.workload, t.size, vms[assign[i]]}
	}
	if err := writeCSVAtomic(args[3], []string{"task_id", "workload", "size", "vm"}, out); err != nil {
		return err
	}
	if len(args) == 5 {
		var rows [][]string
		for _, x := range []metrics{ml, mr} {
			rows = append(rows, []string{x.name, f(x.makespan), f(x.mean), f(x.minLoad), f(x.imbalance),
				f(x.ratio), f(x.stddev), f(x.cv), f(x.utilization), f(x.speedup), f(x.lowerBound), f(x.gapLB)})
		}
		hdr := []string{"algorithm", "makespan_est_s", "mean_load_s", "min_load_s", "imbalance_s", "ratio_max_mean",
			"stddev_s", "cv", "utilization", "speedup", "lower_bound_s", "gap_to_lower_bound"}
		if err := writeCSVAtomic(args[4], hdr, rows); err != nil {
			return err
		}
	}
	printReport(tasks, vms, ml, mr, assign)
	fmt.Printf("Scheduled %d tasks across %d VMs (LPT): %s\n", len(tasks), m, args[3])
	return nil
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "Error:", err)
		os.Exit(1)
	}
}
