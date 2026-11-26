#!/usr/bin/env bash
# TD3 : exécute une tâche sur une VM via gcloud compute ssh.
# Usage : ./scripts/run_task.sh <task_id> <workload> <size> <vm>
set -u
TASK_ID="$1"; WORKLOAD="$2"; SIZE="$3"; VM="$4"
ZONE="${ZONE:-europe-west9-a}"          # adapte à ta zone
REMOTE_BIN="${REMOTE_BIN:-~/bin}"       # dossier des binaires sur la VM
OUT="results/${TASK_ID}.out"; ERR="results/${TASK_ID}.err"

gcloud compute ssh "$VM" --zone "$ZONE" --command "$REMOTE_BIN/$WORKLOAD --size $SIZE" >"$OUT" 2>"$ERR"
rc=$?
if [ $rc -ne 0 ]; then
  echo "FAILED  $TASK_ID on $VM (exit $rc)" >&2
  exit $rc
fi
echo "OK      $TASK_ID on $VM"
