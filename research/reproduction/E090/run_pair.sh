#!/bin/bash
# E090-r01 confirmation pair: fresh matched control (arm A) and candidate arm loads in one
# pair directory. Order AB starts with the control, BA with the candidate.
# usage: bash run_pair.sh ARTIFACT_ROOT CANDIDATE_ARM PAIR ORDER
set -euo pipefail
ROOT=${1:?usage: run_pair.sh ROOT CAND ARM PAIR ORDER}
CAND=${2:?candidate arm}
PAIR=${3:?pair number}
ORDER=${4:?AB or BA}
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/arms.sh"
case "$ORDER" in AB|BA) ;; *) echo "order must be AB or BA" >&2; exit 2 ;; esac

run_one() {  # arm, dir, port
  local arm=$1 dir=$2 port=$3
  [ -f "$dir/done" ] && { echo "$dir already done"; return 0; }
  arm_params "$arm"
  local busy
  busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$busy" ] || { echo "cards busy: $busy" >&2; return 1; }
  [ -z "$(pgrep -ax strata-split-2 || true)" ] || { echo "engine already running" >&2; return 1; }
  ! ss -ltn 2>/dev/null | grep -q ":$port " || { echo "port $port busy" >&2; return 1; }
  rm -rf "$dir"; mkdir -p "$dir"
  bash "$HERE/e090_arm.sh" "$dir" "$port" "$SPEC" "$LOOKUP" "${EXTRA[@]}" > "$dir/driver.log" 2>&1
  python3 - "$dir/bench.json" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
missing = [k for k in ("fresh", "edit", "long", "medium") if k not in b]
if missing:
    raise SystemExit(f"bench.json missing {missing}")
PY
  touch "$dir/done"
  echo "pair $PAIR arm $arm done $(date -Is)"
}

PDIR=$ROOT/pairs/pair-$PAIR
if [ "$ORDER" = AB ]; then
  run_one A "$PDIR/control" $((19900 + 10#$PAIR * 2))
  run_one "$CAND" "$PDIR/candidate" $((19900 + 10#$PAIR * 2 + 1))
else
  run_one "$CAND" "$PDIR/candidate" $((19900 + 10#$PAIR * 2))
  run_one A "$PDIR/control" $((19900 + 10#$PAIR * 2 + 1))
fi
