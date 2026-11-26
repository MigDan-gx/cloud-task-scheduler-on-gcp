#!/usr/bin/env bash
# Tests A-E du TD4 (aucune VM nécessaire). Depuis la racine : ./tests/run_tests.sh
set -u
BIN=./bin/round_robin_scheduler
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail=0

mk_tasks()    { { echo "task_id,workload,size"; for i in $(seq 1 "$1"); do echo "T$i,cpu_task,$((i*1000))"; done; } > "$TMP/tasks.csv"; }
mk_machines() { { echo "vm"; for i in $(seq 1 "$1"); do echo "vm$i"; done; } > "$TMP/machines.csv"; }
count_vm()    { tail -n +2 "$TMP/alloc.csv" | awk -F, -v v="$1" '$4==v' | wc -l; }
check()       { if [ "$2" = "$3" ]; then echo "  OK  $1"; else echo "  FAIL $1 (attendu '$3', obtenu '$2')"; fail=1; fi; }

echo "Cas A : 6 tâches, 3 VM -> 2 par VM"
mk_tasks 6; mk_machines 3; $BIN "$TMP/tasks.csv" "$TMP/machines.csv" "$TMP/alloc.csv" >/dev/null
check "vm1" "$(count_vm vm1)" 2; check "vm2" "$(count_vm vm2)" 2; check "vm3" "$(count_vm vm3)" 2

echo "Cas B : 5 tâches, 2 VM -> 3 et 2"
mk_tasks 5; mk_machines 2; $BIN "$TMP/tasks.csv" "$TMP/machines.csv" "$TMP/alloc.csv" >/dev/null
check "vm1" "$(count_vm vm1)" 3; check "vm2" "$(count_vm vm2)" 2

echo "Cas C : 2 tâches, 3 VM -> 1, 1, 0"
mk_tasks 2; mk_machines 3; $BIN "$TMP/tasks.csv" "$TMP/machines.csv" "$TMP/alloc.csv" >/dev/null
check "vm1" "$(count_vm vm1)" 1; check "vm2" "$(count_vm vm2)" 1; check "vm3" "$(count_vm vm3)" 0

echo "Cas D : 5 tâches, 0 VM -> erreur, pas d'allocation"
mk_tasks 5; echo "vm" > "$TMP/machines.csv"; rm -f "$TMP/alloc.csv"
$BIN "$TMP/tasks.csv" "$TMP/machines.csv" "$TMP/alloc.csv" 2>/dev/null; rc=$?
check "code retour non nul" "$([ $rc -ne 0 ] && echo yes || echo no)" yes
check "aucun fichier créé" "$([ -e "$TMP/alloc.csv" ] && echo yes || echo no)" no

echo "Cas E : identifiants de tâche dupliqués -> erreur"
printf 'task_id,workload,size\nT1,cpu_task,10\nT1,cpu_task,20\n' > "$TMP/tasks.csv"; mk_machines 2; rm -f "$TMP/alloc.csv"
$BIN "$TMP/tasks.csv" "$TMP/machines.csv" "$TMP/alloc.csv" 2>/dev/null; rc=$?
check "code retour non nul" "$([ $rc -ne 0 ] && echo yes || echo no)" yes
check "aucun fichier créé" "$([ -e "$TMP/alloc.csv" ] && echo yes || echo no)" no

echo "Bonus : déterminisme (même entrée -> même sortie)"
mk_tasks 7; mk_machines 3
$BIN "$TMP/tasks.csv" "$TMP/machines.csv" "$TMP/a1.csv" >/dev/null
$BIN "$TMP/tasks.csv" "$TMP/machines.csv" "$TMP/a2.csv" >/dev/null
check "a1 == a2" "$(cmp -s "$TMP/a1.csv" "$TMP/a2.csv" && echo same || echo diff)" same

echo "Bonus : ordre des tâches inversé -> affectations différentes"
{ head -n 1 "$TMP/tasks.csv"; tail -n +2 "$TMP/tasks.csv" | tac; } > "$TMP/tasks_rev.csv"
$BIN "$TMP/tasks_rev.csv" "$TMP/machines.csv" "$TMP/a3.csv" >/dev/null
t2a=$(grep '^T2,' "$TMP/a1.csv" | cut -d, -f4); t2b=$(grep '^T2,' "$TMP/a3.csv" | cut -d, -f4)
check "T2 change de VM ($t2a -> $t2b)" "$([ "$t2a" != "$t2b" ] && echo yes || echo no)" yes

[ $fail -eq 0 ] && echo && echo "TOUS LES TESTS PASSENT" || { echo; echo "ECHEC"; exit 1; }
