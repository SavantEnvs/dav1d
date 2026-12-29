#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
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

# 1) Known-answer decode tests: the dav1d CLI's md5 of the decoded frames of committed IVF streams
#    (the ones that seed the fuzz targets) must equal the golden values recorded from the unmodified build.
DAV1D="$SRC/build-tests/tools/dav1d"
CHECKASM="$SRC/build-tests/tests/checkasm"
[ -x "$DAV1D" ] && [ -x "$CHECKASM" ] || { echo "build-tests binaries missing: mayhem/build.sh must build them" >&2; emit_ctrf dav1d 0 1 0; exit 1; }

passed=0 ; failed=0
SEEDS="$SRC/mayhem/dav1d_fuzzer/testsuite"
while read -r seed want; do
  got=$("$DAV1D" -i "$SEEDS/$seed" --muxer md5 -o - 2>/dev/null | tail -n1)
  if [ "$got" = "$want" ]; then passed=$((passed+1)); else failed=$((failed+1)); echo "FAIL decode $seed: got '$got' want '$want'" >&2; fi
done <<'LIST'
seed001.ivf d82139ca06b166042bfc2ac02500627e
seed003.ivf 538578cfb6f80bfe9d11c50648d2388e
seed006.ivf ea4c6aa2e6437f9beffca95b395b5299
seed007.ivf 9c4a60481b7797059d7f6c166929e8d4
seed011.ivf 48055747e115340d0986925fa1cd639e
LIST

# 2) checkasm: dav1d's own suite comparing every asm DSP function against the C reference with random data
#    (fixed seed). Each "[OK]" line is one passed test; any "[FAILED]" line is a failure; it must also end with
#    its "all N tests passed" verdict, so a neutered/no-op binary that prints nothing fails.
out=$("$CHECKASM" 1 2>&1) ; rc=$?
ok=$(printf '%s\n' "$out" | grep -c '\[OK\]' || true)
bad=$(printf '%s\n' "$out" | grep -c '\[FAILED\]' || true)
passed=$((passed+ok)) ; failed=$((failed+bad))
if [ "$rc" -ne 0 ] || ! printf '%s\n' "$out" | grep -q '^checkasm: all [0-9]* tests passed'; then
  failed=$((failed+1)); printf '%s\n' "$out" | tail -n 20 >&2
fi
emit_ctrf "dav1d-checkasm+md5" "$passed" "$failed" 0
