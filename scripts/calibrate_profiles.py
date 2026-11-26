#!/usr/bin/env python3
"""Calibre profiles.csv (temps = a * size^b) à partir de mesures TD1.
Entrée  : benchmarks.csv  (workload,size,seconds) - au moins 2 tailles distinctes par workload.
Sortie  : profiles.csv    (workload,a,b)
Usage   : python3 scripts/calibrate_profiles.py data/benchmarks.csv data/profiles.csv
Méthode : régression linéaire sur log(seconds) = log(a) + b*log(size).
"""
import csv, math, sys
from collections import defaultdict

def main(src, dst):
    pts = defaultdict(list)
    with open(src, newline="") as fh:
        for r in csv.DictReader(fh):
            s, t = float(r["size"]), float(r["seconds"])
            if s <= 0 or t <= 0:
                sys.exit(f"Erreur : size et seconds doivent être > 0 ({r})")
            pts[r["workload"].strip()].append((math.log(s), math.log(t)))
    rows = []
    for w, p in sorted(pts.items()):
        if len({x for x, _ in p}) < 2:
            sys.exit(f"Erreur : {w} a besoin d'au moins 2 tailles distinctes")
        n = len(p); mx = sum(x for x, _ in p) / n; my = sum(y for _, y in p) / n
        b = sum((x - mx) * (y - my) for x, y in p) / sum((x - mx) ** 2 for x, _ in p)
        a = math.exp(my - b * mx)
        ss_tot = sum((y - my) ** 2 for _, y in p)
        ss_res = sum((y - (math.log(a) + b * x)) ** 2 for x, y in p)
        r2 = 1 - ss_res / ss_tot if ss_tot else 1.0
        print(f"{w}: a={a:.6g} b={b:.3f} R2={r2:.4f} ({n} mesures)")
        rows.append((w, f"{a:.6g}", f"{b:.4f}"))
    with open(dst, "w", newline="") as fh:
        wr = csv.writer(fh, lineterminator="\n"); wr.writerow(["workload", "a", "b"]); wr.writerows(rows)
    print(f"Écrit : {dst}")

if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
