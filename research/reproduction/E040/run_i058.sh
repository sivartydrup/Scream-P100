#!/bin/bash
# I058: fix the park/eviction held-bytes double count.
#
# Same adaptive aligned-retention toggles as I057, with Session::bytes_held() counting
# each shared checkpoint State once. Cells:
#   b13g     normal 32K, 1,300 MiB: exact 1,319 with the older > 95% (1,235) -> drop; no eviction
#   b12g     normal 32K, 1,250 MiB: same drop; last-only exact (~1,154) must fit the 95% (1,187.5)
#   b12g-br  the 26,094 branch at 1,250 MiB: drop -> fallback to the 16,384 checkpoint
#
# Gate: exact parked bytes, no eviction, bitwise reuse/control, stock-bitwise normal cells,
# the drop log and the 16,384 branch fallback.
# usage: bash run_i058.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail

ROOT=${1:?usage: run_i058.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-19700}
HERE=$(cd "$(dirname "$0")" && pwd)
WT_ENGINE=${WT_ENGINE:-/home/trav/p100-research/i058}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
STOCK=${STOCK:-/home/trav/p100-research/artifacts/I050/r01}
PY=${PY:-python3}
PYV=${PYV:-$STRATA_DIR/.venv/bin/python}
BRANCH_CHARS=${BRANCH_CHARS:-87500}

mkdir -p "$ROOT"
[ -x "$EXE" ] || { echo "missing I058 binary $EXE" >&2; exit 1; }
got=$(sha256sum "$EXE" | cut -d' ' -f1)
if [ -n "${EXPECT_SHA:-}" ] && [ "$got" != "$EXPECT_SHA" ]; then
  echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1
fi
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
{
  echo "# I058 preflight $(date -Is)"
  echo "engine_worktree=$WT_ENGINE head=$(git -C "$WT_ENGINE" rev-parse HEAD)"
  echo "exe=$EXE sha256=$got"
  echo "branch_chars=$BRANCH_CHARS"
  echo "placement_sha256=$(sha256sum "$PLACEMENT" | cut -d' ' -f1)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
} > "$ROOT/preflight.txt" 2>&1

cat > "$ROOT/paths-32k.json" <<'JSON'
{"paths": [
  {"id": "control", "tokens": [19, 19, 22, 198, 198], "source": "447", "arm": "control"},
  {"id": "reuse", "tokens": [19, 18, 22, 198, 198], "source": "437", "arm": "reuse"}
]}
JSON

n=0
valid() {
  "$PY" - "$1" <<'PY'
import json, sys
try:
    sys.exit(0 if json.load(open(sys.argv[1])).get("valid") else 1)
except Exception:
    sys.exit(1)
PY
}
check_idle() {
  local busy
  busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$busy" ] || { echo "cards busy before arm: $busy" >&2; exit 1; }
}
run_one() {
  local matrix=$1 scenario=$2 stratum=$3 arm=$4 extra=${5:-}
  local obs="$matrix/$scenario/$stratum/$arm"
  if [ "${RESUME:-1}" = "1" ] && [ -f "$obs/result.json" ] && valid "$obs/result.json"; then
    echo "=== $(date -Is) $scenario/$stratum/$arm ($matrix) already valid; skip"; return 0
  fi
  check_idle
  local port=$((PORT_BASE + n)); n=$((n + 1))
  echo "=== $(date -Is) matrix=$matrix scenario=$scenario stratum=$stratum arm=$arm port=$port extra=$extra"
  set +e
  # shellcheck disable=SC2086
  "$PY" "$HERE/i050_matrix.py" --worktree "$WT_ENGINE" --exe "$EXE" --out-root "$matrix" \
    --strata-dir "$STRATA_DIR" --shared-profile "$SHARED_PROFILE" --placement "$PLACEMENT" \
    --scenario "$scenario" --stratum "$stratum" --arm "$arm" --port "$port" \
    --branch-chars "$BRANCH_CHARS" --logit-trajectory --paths-spec "$ROOT/paths-32k.json" $extra \
    2>&1 | tee "$matrix/${scenario}-${stratum}-${arm}.log"
  local rc=${PIPESTATUS[0]}
  set -e
  echo "--- $(date -Is) exit=$rc"
  sleep 8
}

ADAPT="--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_ADAPT=1 --extra-env FNX_CKPT_ALIGN_MARGIN=5"
mkdir -p "$ROOT/b13g/branch/32k" "$ROOT/b12g/branch/32k" "$ROOT/b12g-br/branch_trunc/32k"

run_one "$ROOT/b13g" branch 32k reuse "$ADAPT --expect-cache-n 28672 --cache-mib 1300"
run_one "$ROOT/b13g" branch 32k control "$ADAPT --cache-mib 1300"

run_one "$ROOT/b12g" branch 32k reuse "$ADAPT --expect-cache-n 28672 --cache-mib 1250"
run_one "$ROOT/b12g" branch 32k control "$ADAPT --cache-mib 1250"

run_one "$ROOT/b12g-br" branch_trunc 32k reuse "$ADAPT --expect-cache-n 16384 --cache-mib 1250"
run_one "$ROOT/b12g-br" branch_trunc 32k control "$ADAPT --cache-mib 1250"

"$PYV" "$HERE/i050_compare.py" --root "$ROOT/b13g" --label "I058 1.3G" > "$ROOT/compare-b13g.log" 2>&1 || true
"$PYV" "$HERE/i050_compare.py" --root "$ROOT/b12g" --label "I058 1.25G" > "$ROOT/compare-b12g.log" 2>&1 || true
"$PYV" "$HERE/i050_compare.py" --root "$ROOT/b12g-br" --label "I058 1.25G branch" > "$ROOT/compare-br.log" 2>&1 || true
"$PYV" "$HERE/i051_stock.py" --stock "$STOCK" --root "$ROOT" --cells b13g:32k,b12g:32k \
  > "$ROOT/compare-stock.log" 2>&1 || true
"$PYV" "$HERE/s4_manifest.py" --root "$ROOT" > /dev/null 2>&1 || true
echo "i058 done $(date -Is)" > "$ROOT/DONE"
