#!/usr/bin/env bash
# Run both JIT settings against the same two Node.js baselines.
set -euo pipefail
cd "$(dirname "$0")/../.."
here=experiments/llvm
samples=${SAMPLES:-15}
[[ "$samples" =~ ^[1-9][0-9]*$ ]] && (( samples >= 3 && samples % 2 == 1 )) ||
    { echo 'SAMPLES must be odd and at least 3' >&2; exit 2; }
bin=$(command -v "${SQGI_BIN:-sqgi}")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
pin=()
if [[ -n "${CPU:-}" ]]; then pin=(taskset -c "$CPU"); fi
unset SQGI_JIT_TRACE SQGI_JIT_THRESHOLD
sha256sum "$bin" > "$work/binary.sha256"
cp "$here"/{package.json,package-lock.json,bench.mjs} "$work/"
(cd "$work" && npm ci --ignore-scripts --no-audit --no-fund --prefer-offline --silent)
node "$here/fixtures.mjs" "$work"
{
    echo "# $(uname -m), CPU ${CPU:-unrestricted}, $samples samples after 4 warmups. Unit: microsecond"
    echo "# $("$bin" --version 2>&1), node $(node --version)"
    echo "# $(cat "$work/binary.sha256")"
    node -p '"# "+JSON.stringify(require("./experiments/llvm/package.json").dependencies)'
    "${pin[@]}" node "$work/bench.mjs" "$work" "$samples"
    for jit in 0 1; do
        SQGI_JIT=$jit "${pin[@]}" "$bin" "$here/bench.nut" "$work" "$samples"
    done
} > "$work/samples.txt"
sha256sum --check --quiet "$work/binary.sha256"
node "$here/report.mjs" "$work/samples.txt"
if [[ -n "${SAVE:-}" ]]; then cp "$work/samples.txt" "$SAVE"; fi
