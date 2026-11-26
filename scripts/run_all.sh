#!/usr/bin/env bash
# TD4 : exécute une allocation (manuelle par défaut, ou générée si passée en argument).
# Usage : ./scripts/run_all.sh [data/allocation_rr.csv]
set -u
INPUT="${1:-data/allocation_manual.csv}"
[ -f "$INPUT" ] || { echo "Erreur : $INPUT introuvable" >&2; exit 1; }
mkdir -p results

declare -A PID_TASK
tail -n +2 "$INPUT" | tr -d '\r' | while IFS=, read -r task_id workload size vm; do
  [ -z "$task_id" ] && continue
  echo "$task_id $workload $size $vm"
done > /tmp/run_all_tasks.$$

# Une tâche = un processus en arrière-plan (&), y compris plusieurs sur la même VM.
while read -r task_id workload size vm; do
  ./scripts/run_task.sh "$task_id" "$workload" "$size" "$vm" &
  PID_TASK[$!]="$task_id"
done < /tmp/run_all_tasks.$$
rm -f /tmp/run_all_tasks.$$

# Un seul wait global, mais on récupère le code retour de chaque tâche.
failed=0
for pid in "${!PID_TASK[@]}"; do
  wait "$pid" || { echo "Échec de la tâche ${PID_TASK[$pid]}" >&2; failed=$((failed+1)); }
done

echo "Terminé : $failed tâche(s) en échec."
[ "$failed" -eq 0 ]
