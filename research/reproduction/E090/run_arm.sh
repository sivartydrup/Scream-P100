#!/bin/bash
# E090-r01 screening: one fresh S1 load an arm on the B002 S1 binary c0edbf9b with the I040
# profile. A is the control (spec 4, lookup 15); B/C vary the MTP chain cap; D removes n-gram
# lookup drafts; E uses the Q4_0 draft experts; F fixes the chain length.
# Arm C runs only if B reaches the +1% mean-edit screen; F only if the chain length is implicated.
# usage: bash run_arm.sh ARTIFACT_ROOT ARM [PORT]
set -euo pipefail
ROOT=${1:?usage: run_arm.sh ARTIFACT_ROOT ARM [PORT]}
ARM=${2:?arm A..F}
PORT=${3:-}
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/arms.sh"
WT=/home/trav/p100-research/i034
EXE=$WT/build/split/strata-split-2
arm_params "$ARM"
PORT=${PORT:-$(case "$ARM" in A) echo 19860;; B) echo 19861;; C) echo 19862;; D) echo 19863;; E) echo 19864;; F) echo 19865;; esac)}
RUN=$ROOT/screen/$ARM
[ -f "$RUN/done" ] && { echo "$RUN already done"; exit 0; }

busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards busy: $busy" >&2; exit 1; }
left=$(pgrep -ax strata-split-2 || true)
[ -z "$left" ] || { echo "engine already running: $left" >&2; exit 1; }
! ss -ltn 2>/dev/null | grep -q ":$PORT " || { echo "port $PORT busy" >&2; exit 1; }

rm -rf "$RUN"; mkdir -p "$RUN"
bash "$HERE/e090_arm.sh" "$RUN" "$PORT" "$SPEC" "$LOOKUP" "${EXTRA[@]}" > "$RUN/driver.log" 2>&1
python3 - "$RUN/bench.json" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
missing = [k for k in ("fresh", "edit", "long", "medium") if k not in b]
if missing:
    raise SystemExit(f"bench.json missing {missing}")
print("arm", sys.argv[1], "fresh", b["fresh"]["tok_s"], "py", b["edit"]["py"], "md", b["edit"]["md"],
      "read", b["long"]["read_tok_s"], "write", b["long"]["write_tok_s"], "med36", b["medium"]["36000"]["tok_s"])
PY
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards busy after arm $ARM: $busy" >&2; exit 1; }
touch "$RUN/done"
echo "arm $ARM done $(date -Is)"
