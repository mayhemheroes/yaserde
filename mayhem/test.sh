#!/usr/bin/env bash
#
# mayhem/test.sh — RUN yaserde's FULL upstream test suite (unit + integration + doc
# tests across the whole cargo workspace: yaserde, yaserde_derive, examples), already
# compiled by mayhem/build.sh (cargo test --no-run into mayhem/test-target with the
# project's normal flags). Parses cargo's `test result:` summaries into CTRF.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

TEST_TARGET_DIR="$SRC/mayhem/test-target"
[ -d "$TEST_TARGET_DIR" ] || { echo "ERROR: $TEST_TARGET_DIR missing — build.sh should have built the test suite" >&2; emit_ctrf cargo-test 0 1; exit 1; }

# Everything is already compiled (build.sh ran `cargo test --no-run` into the same
# CARGO_TARGET_DIR with the same flags); this invocation just RUNS the binaries.
out="$(env -u RUSTFLAGS -u CFLAGS -u CXXFLAGS CARGO_TARGET_DIR="$TEST_TARGET_DIR" \
         cargo test --workspace 2>&1)"
rc=$?
echo "$out"

# Sum every `test result: ok. P passed; F failed; I ignored; ...` line (one per test
# binary + one per doc-test run).
read -r passed failed skipped < <(printf '%s\n' "$out" | awk '
  /^test result:/ {
    for (i = 1; i <= NF; i++) {
      if ($(i+1) == "passed;")  p += $i
      if ($(i+1) == "failed;")  f += $i
      if ($(i+1) == "ignored;") s += $i
    }
  }
  END { print p+0, f+0, s+0 }')

if [ "$(( passed + failed ))" -eq 0 ]; then
  echo "ERROR: no cargo test results parsed — suite did not run" >&2
  emit_ctrf cargo-test 0 1
  exit 1
fi
# cargo test failing without a parsed failure (e.g. a compile/link error) still fails.
if [ "$rc" -ne 0 ] && [ "$failed" -eq 0 ]; then failed=1; fi

emit_ctrf cargo-test "$passed" "$failed" "$skipped"
