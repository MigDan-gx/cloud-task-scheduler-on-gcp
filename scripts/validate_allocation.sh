#!/usr/bin/env bash
# Partie 4 : valide une allocation avant de toucher à GCP.
# Usage : ./scripts/validate_allocation.sh data/tasks.csv data/machines.csv data/allocation_rr.csv
set -u
T="${1:-data/tasks.csv}"; M="${2:-data/machines.csv}"; A="${3:-data/allocation_rr.csv}"
err=0; bad() { echo "INVALIDE : $1"; err=1; }

[ "$(head -n 1 "$A" | tr -d '\r')" = "task_id,workload,size,vm" ] || bad "en-tête incorrect"
[ "$(tail -n +2 "$A" | wc -l)" -eq "$(tail -n +2 "$T" | wc -l)" ] || bad "nombre de lignes différent de tasks.csv"
# chaque tâche exactement une fois, avec workload et size inchangés
diff <(tail -n +2 "$T" | tr -d '\r' | cut -d, -f1-3) <(tail -n +2 "$A" | tr -d '\r' | cut -d, -f1-3) >/dev/null \
  || bad "tâches manquantes, en trop, modifiées ou dans un autre ordre"
# chaque VM allouée appartient à machines.csv
while IFS=, read -r _ _ _ vm; do
  grep -qx "$vm" <(tail -n +2 "$M" | tr -d '\r') || bad "VM inconnue : $vm"
done < <(tail -n +2 "$A" | tr -d '\r')

[ $err -eq 0 ] && echo "Allocation valide : $A"
exit $err
