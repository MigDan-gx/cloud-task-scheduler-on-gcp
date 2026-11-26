#!/usr/bin/env bash
# Tests du scheduler LPT (aucune VM nécessaire). Depuis la racine : ./tests/run_tests_lpt.sh
set -u
BIN=./bin/lpt_scheduler
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail=0
printf 'workload,a,b\nw,1,1\n' > "$TMP/profiles.csv"       # durée estimée = size (secondes)

mk_tasks()    { { echo "task_id,workload,size"; i=1; for s in "$@"; do echo "T$i,w,$s"; i=$((i+1)); done; } > "$TMP/tasks.csv"; }
mk_machines() { { echo "vm"; for i in $(seq 1 "$1"); do echo "vm$i"; done; } > "$TMP/machines.csv"; }
runlpt()      { $BIN "$TMP/tasks.csv" "$TMP/machines.csv" "$TMP/profiles.csv" "$TMP/alloc.csv" > "$TMP/out.txt" 2> "$TMP/err.txt"; }
lpt_cmax()    { grep -o 'LPT makespan estimé : [0-9.]*' "$TMP/out.txt" | grep -o '[0-9.]*$'; }
rr_cmax()     { grep -o 'RR makespan estimé : [0-9.]*' "$TMP/out.txt" | grep -o '[0-9.]*$'; }
vm_of()       { grep "^$1," "$TMP/alloc.csv" | cut -d, -f4; }
check()       { if [ "$2" = "$3" ]; then echo "  OK  $1"; else echo "  FAIL $1 (attendu '$3', obtenu '$2')"; fail=1; fi; }

echo "L1 : LPT bat Round-Robin (tailles 10,1,10,1 sur 2 VM)"
mk_tasks 10 1 10 1; mk_machines 2; runlpt
check "Cmax LPT = 11" "$(lpt_cmax)" 11.0000; check "Cmax RR = 20" "$(rr_cmax)" 20.0000
check "T1 et T3 sur des VM différentes" "$([ "$(vm_of T1)" != "$(vm_of T3)" ] && echo yes || echo no)" yes

echo "L2 : exemple de Graham (3,3,2,2,2 sur 2 VM) -> LPT=7, optimal=6 (borne 7/6 atteinte)"
mk_tasks 3 3 2 2 2; mk_machines 2; runlpt
check "Cmax LPT = 7 (pas optimal)" "$(lpt_cmax)" 7.0000

echo "L3 : tâches identiques (6 tâches, 3 VM) -> 2 par VM"
mk_tasks 5 5 5 5 5 5; mk_machines 3; runlpt
for v in vm1 vm2 vm3; do check "$v a 2 tâches" "$(tail -n +2 "$TMP/alloc.csv" | awk -F, -v v=$v '$4==v' | wc -l)" 2; done

echo "L4 : 1 seule VM -> toutes les tâches dessus, Cmax = somme"
mk_tasks 4 3 2; mk_machines 1; runlpt
check "Cmax = 9" "$(lpt_cmax)" 9.0000

echo "L5 : plus de VM que de tâches (2 tâches, 3 VM) -> une VM reste vide"
mk_tasks 8 2; mk_machines 3; runlpt
check "Cmax = 8 (= plus grosse tâche)" "$(lpt_cmax)" 8.0000

echo "L6 : déterminisme"
mk_tasks 7 3 9 3 1 8; mk_machines 3; runlpt; cp "$TMP/alloc.csv" "$TMP/a1.csv"; runlpt
check "deux exécutions identiques" "$(cmp -s "$TMP/a1.csv" "$TMP/alloc.csv" && echo same || echo diff)" same

echo "L7 : allocation conforme TD3 (validate_allocation.sh)"
cp "$TMP/tasks.csv" "$TMP/t_ok.csv"
./scripts/validate_allocation.sh "$TMP/t_ok.csv" "$TMP/machines.csv" "$TMP/alloc.csv" >/dev/null
check "allocation valide" "$?" 0

echo "L8 : entrées invalides -> erreur et aucun fichier"
expect_error() { rm -f "$TMP/alloc.csv"; runlpt; rc=$?
  check "$1 : code retour non nul" "$([ $rc -ne 0 ] && echo yes || echo no)" yes
  check "$1 : aucun fichier créé" "$([ -e "$TMP/alloc.csv" ] && echo yes || echo no)" no; }
mk_tasks 5 4; echo "vm" > "$TMP/machines.csv";                       expect_error "0 VM"
mk_tasks 5 4; mk_machines 2; printf 'task_id,workload,size\nT1,w,5\nT1,w,4\n' > "$TMP/tasks.csv"; expect_error "ID dupliqué"
printf 'task_id,workload,size\nT1,inconnu,5\n' > "$TMP/tasks.csv";   expect_error "workload sans profil"
printf 'task_id,workload,size\nT1,w,abc\n' > "$TMP/tasks.csv";       expect_error "size non numérique"
printf 'task_id,workload,size\nT1,w,-3\n' > "$TMP/tasks.csv";        expect_error "size négative"

[ $fail -eq 0 ] && echo && echo "TOUS LES TESTS LPT PASSENT" || { echo; echo "ECHEC"; exit 1; }
