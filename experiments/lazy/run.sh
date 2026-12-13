#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
samples=${SAMPLES:-15}
[[ "$samples" =~ ^[1-9][0-9]*$ ]] && (( samples >= 3 && samples % 2 == 1 )) ||
    { echo 'SAMPLES must be odd and at least 3' >&2; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
node experiments/llvm/fixtures.mjs "$tmp"
pin=()
if [[ -n "${CPU:-}" ]]; then pin=(taskset -c "$CPU"); fi
{
    echo "# $(uname -m), CPU ${CPU:-unrestricted}, $(experiments/llvm/sqgi.sh --version 2>&1)"
    "${pin[@]}" experiments/llvm/sqgi.sh experiments/lazy/bench.nut "$tmp" "$samples"
} > "$tmp/results.txt"
awk -f experiments/lazy/report.awk "$tmp/results.txt"
if [[ -n "${SAVE:-}" ]]; then cp "$tmp/results.txt" "$SAVE"; fi
