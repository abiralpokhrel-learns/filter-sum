#!/usr/bin/env bash
# Run every variant, overflow tests, and several seeds.
# (cocotb 1.9 make can exit 0 on test failure, so check the log too.)
set -uo pipefail
cd "$(dirname "$0")/tb"
fail=0
run() {
  echo "=== $* ==="
  log=$(mktemp)
  if ! "$@" >"$log" 2>&1 || grep -qE 'FAIL=[1-9]|%Error' "$log"; then
    grep -E 'TESTS=|FAIL|%Error|AssertionError' "$log" | head -5
    echo "FAILED: $*"
    fail=1
  else
    grep -E 'TESTS=' "$log"
  fi
  rm -f "$log"
}
for v in simple pipe x4; do
  run make VARIANT=$v
  run make VARIANT=$v SMALL=1 TEST=overflow
done
for seed in 2 3 42; do
  run env FILTER_SUM_SEED=$seed make VARIANT=simple
done
[ $fail -eq 0 ] && echo "ALL PASS" || echo "SOME FAILED"
exit $fail
