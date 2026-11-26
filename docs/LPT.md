# LPT (Longest Processing Time first) pour VM homogènes

## 1. Le problème que LPT résout

On a **n tâches** indépendantes et **m machines identiques** (même type de VM). Chaque tâche j a une durée estimée *p_j*. On veut les répartir pour que **la dernière VM finisse le plus tôt possible**. Cette durée totale, le **makespan**, vaut Cmax = max des charges des VM (la charge d'une VM est la somme des durées des tâches qu'elle reçoit).

Ce problème s'appelle P||Cmax en ordonnancement. Il est NP-difficile : pas d'algorithme exact rapide connu, donc on utilise des heuristiques. LPT en est une, très simple et très bonne.

## 2. L'idée, en une phrase

> Placer les **grosses tâches d'abord**, chacune sur la **VM la moins chargée du moment** : les petites tâches, placées à la fin, comblent les écarts restants.

Analogie : remplir des seaux avec des cailloux de tailles différentes. Si on verse les gros cailloux en dernier, un seau déborde. Si on pose les gros d'abord et le sable ensuite, les seaux finissent presque au même niveau.

## 3. L'algorithme

```
1. estimer p_j pour chaque tâche            (p_j = a * size^b, voir §5)
2. trier les tâches par p_j décroissant      (égalité : ordre du fichier)
3. charge[v] = 0 pour chaque VM v
4. pour chaque tâche dans l'ordre trié :
       v* = VM avec la plus petite charge   (égalité : première VM de machines.csv)
       affecter la tâche à v*
       charge[v*] += p_j
```

Complexité : O(n log n) pour le tri, plus O(n·m) pour les recherches (O(n log m) avec un tas, inutile ici). Le résultat est **déterministe**.

## 4. Exemple pas à pas (premier jeu de tâches légères, 3 VM)

> Cet exemple utilise le premier jeu de tâches (tâches courtes) et des profils provisoires. Les résultats finaux, avec les tâches alourdies et les profils calibrés, sont dans le [README](../README.md#results).

Durées estimées avec les paramètres de `data/profiles.csv` (valeurs provisoires, voir §5) :

| Étape | Tâche | p_j (s) | Charges avant (vm1 / vm2 / vm3) | Choix | Charges après |
|---|---|---|---|---|---|
| 1 | T5 | 2.048 | 0 / 0 / 0 | vm1 (égalité) | 2.048 / 0 / 0 |
| 2 | T2 | 2.000 | 2.048 / 0 / 0 | vm2 | 2.048 / 2.000 / 0 |
| 3 | T3 | 1.024 | 2.048 / 2.000 / 0 | vm3 | 2.048 / 2.000 / 1.024 |
| 4 | T8 | 1.024 | 2.048 / 2.000 / 1.024 | vm3 | 2.048 / 2.000 / 2.048 |
| 5 | T1 | 1.000 | 2.048 / 2.000 / 2.048 | vm2 | 2.048 / 3.000 / 2.048 |
| 6 | T7 | 1.000 | 2.048 / 3.000 / 2.048 | vm1 (égalité) | 3.048 / 3.000 / 2.048 |
| 7 | T6 | 0.432 | 3.048 / 3.000 / 2.048 | vm3 | 3.048 / 3.000 / 2.480 |
| 8 | T4 | 0.128 | 3.048 / 3.000 / 2.480 | vm3 | 3.048 / 3.000 / 2.608 |
| 9 | T9 | 0.128 | 3.048 / 3.000 / 2.608 | vm3 | 3.048 / 3.000 / 2.736 |

Résultat : Cmax = 3.048 s. Le Round-Robin, sur les mêmes durées, donne 5.072 s (vm2 reçoit T2, T5 et T8). **Remarque importante :** LPT donne 2, 2 et 5 tâches par VM, alors que le Round-Robin en donne 3, 3, 3. LPT équilibre la **charge**, pas le **nombre de tâches**. C'est précisément la limite du Round-Robin identifiée au TD4.

## 5. Ce dont LPT a besoin (caractéristiques)

| Caractéristique | Détail |
|---|---|
| Entrée obligatoire | une **durée estimée par tâche** (le Round-Robin n'en avait pas besoin) |
| Modèle de durée du projet | `p = a · size^b` par workload (`data/profiles.csv`). Attendus : cpu_task et memory_task proches de b = 1, matrix_task proche de b = 3 (multiplication naïve en n³) |
| Calibration | mesures du TD1 dans `benchmarks.csv` (workload, size, seconds), puis `python3 scripts/calibrate_profiles.py data/benchmarks.csv data/profiles.csv` (régression sur les logarithmes, affiche R²) |
| Machines | **homogènes** : même type de VM, donc même vitesse. LPT ne lit pas leurs capacités. Vérification : `gcloud compute instances list --format="table(name,zone.basename(),machineType.basename())"` |
| Mode | **statique et hors ligne** : toutes les tâches sont connues avant le départ |
| Déterminisme | oui, avec les règles de départage ci-dessus |
| Garantie (Graham, 1969) | Cmax(LPT) ≤ (4/3 − 1/(3m)) · Cmax(optimal). Pour m = 3, au plus 22,2 % au-dessus de l'optimal. Un ordre arbitraire garantit seulement 2 − 1/m |
| Non optimal | exemple 3,3,2,2,2 sur 2 VM : LPT donne 7, l'optimal est 6 (3+3 contre 2+2+2). La borne 7/6 est atteinte (voir test L2) |
| Ce que LPT ignore | la RAM, les I/O, le coût des VM, les vCPU, la contention entre tâches |

> Les valeurs finales de `data/profiles.csv` ont été calibrées sur GCP : cpu_task b ≈ 1,41, matrix_task b ≈ 3,0, memory_task b ≈ 0,89.

## 6. Toutes les métriques

### 6.1 Calculées par l'outil (modèle, avant exécution)

Notation : *L_v* charge de la VM v, *m* nombre de VM, *W = Σ p_j* travail total, *p_max* durée de la plus grosse tâche.

| Métrique | Formule | Lecture |
|---|---|---|
| **Makespan estimé** Cmax | max_v L_v | Durée prévue de l'ensemble. **L'objectif de LPT** |
| Charge moyenne | W / m | Charge idéale si on pouvait couper les tâches |
| Charge minimale | min_v L_v | VM la moins occupée |
| Déséquilibre | Cmax − min L_v | Écart entre la VM la plus et la moins chargée (0 = parfait) |
| Ratio Cmax / moyenne | Cmax · m / W | 1,00 = parfait ; 1,73 = la VM la plus chargée a 73 % de plus que la moyenne |
| Écart-type des charges | √(Σ(L_v − W/m)²/m) | Dispersion des charges |
| Coefficient de variation | écart-type / moyenne | Dispersion relative, comparable entre instances |
| **Utilisation moyenne** | W / (m · Cmax) | Part du temps où les VM travaillent vraiment (1 = aucune VM n'attend) |
| Accélération | W / Cmax | Gain par rapport à une seule VM (maximum m) |
| **Borne inférieure** | max(W/m, p_max) | Aucun ordonnancement ne peut faire mieux |
| Écart à la borne | Cmax / borne − 1 | Marge d'amélioration maximale possible (0 = optimal prouvé) |
| Garantie de Graham | 4/3 − 1/(3m) | Plafond théorique du rapport Cmax / optimal |
| Gain LPT vs Round-Robin | (Cmax_RR − Cmax_LPT) / Cmax_RR | Comparaison à la baseline sur les mêmes durées estimées |
| Nombre de tâches par VM | — | Descriptif : pas équilibré par LPT, et c'est normal |

Elles sont affichées à l'exécution pour **LPT et Round-Robin côte à côte**, et écrites dans `results/lpt_metrics.csv`.

### 6.2 À mesurer sur GCP (réalité, après exécution)

| Métrique | Comment la mesurer |
|---|---|
| **Makespan mesuré** | temps total de `run_all.sh` : `s=$(date +%s.%N); ./scripts/run_all.sh data/allocation_lpt.csv; e=$(date +%s.%N); echo "$e - $s" \| bc` |
| Durée de chaque tâche | durée par tâche, relevée dans la sortie du workload ou avec un `date` dans `run_task.sh` |
| Durée de fin par VM | max des fins de tâches de la VM |
| Erreur de prédiction | \|estimé − mesuré\| / mesuré, par tâche et sur le makespan (si elle est forte, recalibrer `profiles.csv`) |
| Gain réel | (makespan mesuré RR − makespan mesuré LPT) / makespan mesuré RR : à faire **sur les deux allocations**, avec les mêmes tâches, plusieurs répétitions |
| Taux d'échec | tâches en échec / total (déjà détecté par `run_all.sh`) |
| Coût (optionnel) | Σ (durée d'allocation de chaque VM × prix horaire). Les VM étant identiques, coût ≈ m · makespan · prix |

## 7. Pièges et limites

1. **Modèle d'exécution du TD3.** LPT suppose qu'une VM finit quand elle a traité sa charge totale. Dans le TD3, les tâches d'une même VM tournent **en même temps** et se partagent CPU et RAM. Si les tâches sont gourmandes en CPU et plus nombreuses que les vCPU, la VM termine en gros à la somme des travaux : l'hypothèse tient. Si une VM a moins de tâches que de vCPU, elle termine plutôt à la durée de sa plus longue tâche : l'estimation est alors pessimiste. À tester avec les mesures du §6.2.
2. **RAM.** LPT ignore la mémoire : il peut empiler plusieurs `memory_task` sur la même VM. Vérifier la RAM du type de machine (`gcloud compute machine-types describe e2-medium --zone europe-west9-a`).
3. **Qualité de l'estimation.** LPT est aussi bon que les durées qu'on lui donne ; un mauvais b sur matrix_task fausse tout.
4. **Homogénéité.** Si les VM ne sont pas toutes du même type (cas où l'on en changerait une à cause d'une pénurie de capacité), LPT n'est plus approprié : il faut une version tenant compte de la vitesse de chaque VM.
5. **Un seul objectif** : le temps. Pas de coût, pas de RAM, pas de contention. C'est la piste naturelle pour la stratégie finale.

## 8. Utilisation

```bash
go build -o bin/lpt_scheduler scheduler/lpt.go
./tests/run_tests_lpt.sh
./bin/lpt_scheduler data/tasks.csv data/machines.csv data/profiles.csv \
                    data/allocation_lpt.csv results/lpt_metrics.csv
./scripts/validate_allocation.sh data/tasks.csv data/machines.csv data/allocation_lpt.csv
export ZONE=europe-west9-a
./scripts/run_all.sh data/allocation_lpt.csv
```

Le fichier `allocation_lpt.csv` garde le format TD3 (`task_id,workload,size,vm`) et l'ordre de `tasks.csv` : `run_all.sh` n'a pas besoin d'être modifié.
