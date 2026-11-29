#!/usr/bin/env bash
# Runs the workflow benchmark's Python tests (benchmark/test_*.py): the
# simulated owner's conversation loop and the counting script. They use
# stand-ins for Claude Code and EvoClaw, so they need only python3.
set -u
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
make_tmp

unittests() {
  (cd "$ROOT/benchmark" && python3 -B -m unittest discover -s . -p 'test_*.py') > "$TMP/out" 2>&1
}
if ! command -v python3 > /dev/null 2>&1; then
  echo "benchmark.test.sh: python3 not found; the benchmark's tests did not run" >&2
  finish
  exit
fi
check "the benchmark's unit tests pass" unittests
grep -q '^OK' "$TMP/out" || cat "$TMP/out" >&2

finish
