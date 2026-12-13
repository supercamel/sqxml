#!/usr/bin/env bash
# Default to the interpreter. Set SQGI_JIT=1 to opt in to bytecode JIT.
set -eu
export SQGI_JIT="${SQGI_JIT:-0}"
exec "${SQGI_BIN:-sqgi}" "$@"
