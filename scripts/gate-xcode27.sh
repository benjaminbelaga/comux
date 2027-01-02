#!/bin/bash
# gate-xcode27.sh — canonical local build+test gate for Comux on Xcode 27.
#
# WHY THIS EXISTS
#   Building with Xcode 27 needs three adjustments:
#     1. dependency projects generate with deployment targets below Xcode 27's
#        supported floor;
#     2. explicit-modules resolution fails on the generated
#        SwiftTerm/_SubprocessCShims graph, so SWIFT_ENABLE_EXPLICIT_MODULES=NO;
#     3. `tuist generate` re-introduces both on every run, so the patch runs
#        after generate, right before xcodebuild.
#
# Usage:
#   scripts/gate-xcode27.sh                 # full test suite
#   scripts/gate-xcode27.sh --build         # build only (Debug)
#   scripts/gate-xcode27.sh --release       # build only (Release)
#   scripts/gate-xcode27.sh -only-testing:DomainTests/QuotaMonitorTests
#                                           # extra args are forwarded to xcodebuild
# Env:
#   COMUX_DD   override DerivedData path (optional)
#
# FILTER NAMES FOR SWIFT TESTING SUITES
#   -only-testing matches the test TYPE NAME, not the @Suite("…") display string.
#   A filter that matches nothing makes xcodebuild succeed with an empty run, so
#   a targeted run must prove that at least one test executed.
set -eo pipefail
cd "$(dirname "$0")/.."

# One gate per checkout at a time: two concurrent runs would collide in
# Tuist/.build/checkouts and DerivedData. Wait, never fail:
# mkdir is atomic; a lock whose holder pid is gone is reclaimed.
GATE_LOCK="$PWD/.build/gate-xcode27.lock"
GATE_LOCK_WAIT_S="${GATE_LOCK_WAIT_S:-3600}"
mkdir -p "$PWD/.build"
waited=0
until mkdir "$GATE_LOCK" 2>/dev/null; do
  holder="$(cat "$GATE_LOCK/pid" 2>/dev/null || true)"
  if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
    echo "== gate lock: holder pid $holder is gone, reclaiming"
    rm -f "$GATE_LOCK/pid"; rmdir "$GATE_LOCK" 2>/dev/null || true
    continue
  fi
  if [ $((waited % 60)) -eq 0 ]; then echo "== gate lock held by pid ${holder:-?} — waiting (${waited}s)"; fi
  if [ "$waited" -ge "$GATE_LOCK_WAIT_S" ]; then echo "== gate lock: gave up after ${waited}s" >&2; exit 75; fi
  sleep 5; waited=$((waited + 5))
done
echo $$ > "$GATE_LOCK/pid"
trap 'rm -f "$GATE_LOCK/pid"; rmdir "$GATE_LOCK" 2>/dev/null || true' EXIT

MODE=test
CONFIG_ARGS=()
EXTRA=()
while [ $# -gt 0 ]; do
  case "$1" in
    --build)   MODE=build; CONFIG_ARGS=(-configuration Debug);   shift ;;
    --release) MODE=build; CONFIG_ARGS=(-configuration Release); shift ;;
    *) EXTRA+=("$1"); shift ;;
  esac
done

PROVENANCE_ARGS=(
  "COMUX_GIT_SHA=$(git rev-parse HEAD)"
  "COMUX_BUILD_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
)
if [ -z "$(git status --porcelain)" ]; then
  PROVENANCE_ARGS+=("COMUX_GIT_DIRTY=false")
else
  PROVENANCE_ARGS+=("COMUX_GIT_DIRTY=true")
fi

DD_ARGS=()
if [ -n "${COMUX_DD:-}" ]; then DD_ARGS=(-derivedDataPath "$COMUX_DD"); fi
# Checkout-private Clang module cache: the global one keeps .pcm files built
# from an older checkout path.
DD_ARGS+=("MODULE_CACHE_DIR=$PWD/.build/gate-module-cache")

echo "== Xcode: $(xcodebuild -version | head -1)"
echo "== step 1/4 tuist install"
tuist install
# A shared source cache may replace Tuist/.build/checkouts/<pkg> with symlinks,
# which breaks the relative `../../tuist-derived` paths. Materialize the links
# as APFS clones; the cache itself is never modified.
for link in Tuist/.build/checkouts/*; do
  [ -L "$link" ] || continue
  src="$(cd "$link" && pwd -P)"
  rm "$link" && cp -Rc "$src" "$link"
  echo "== materialized symlinked checkout $(basename "$link")"
done
echo "== step 2/4 tuist generate"
tuist generate --no-open
echo "== step 3/4 SwiftTerm metal fix + Xcode-27 deployment-target floor (14.0)"
./scripts/fix-swiftterm-metal.sh
for proj in Tuist/.build/tuist-derived/*/*.xcodeproj; do
  sed -i '' 's/MACOSX_DEPLOYMENT_TARGET = 1[0-3]\.[0-9]*/MACOSX_DEPLOYMENT_TARGET = 14.0/g' \
    "$proj/project.pbxproj"
done
echo "== step 4/4 xcodebuild $MODE (explicit modules off — Xcode 27)"
if [ "$MODE" = test ]; then
  # Targeted runs fail closed: if EXTRA carries any -only-testing:/
  # -skip-testing: argument, xcodebuild can exit 0 having run ZERO tests when the
  # filter matches nothing (see the FILTER NAMES note in the header). So classify
  # the run, and in targeted mode tee the output to a log so we can prove
  # afterwards that at least one test executed. Full mode keeps the exact old
  # invocation, byte for byte.
  # `set -eo pipefail` is untouched: an actual xcodebuild failure still aborts the
  # pipeline (and the script) before any of the checks below, so GATE PASSED stays
  # reachable only after a real, non-empty targeted run (or a full run).
  TARGETED=false
  for extra in "${EXTRA[@]}"; do
    case "$extra" in
      -only-testing:*|-skip-testing:*) TARGETED=true ;;
    esac
  done
  if [ "$TARGETED" = true ]; then
    GATE_TEST_LOG="$PWD/.build/gate-xcode27-test.log"
    xcodebuild test -scheme Comux -workspace Comux.xcworkspace \
      -destination 'platform=macOS,arch=arm64' -skipMacroValidation \
      SWIFT_ENABLE_EXPLICIT_MODULES=NO "${DD_ARGS[@]}" "${PROVENANCE_ARGS[@]}" "${EXTRA[@]}" \
      2>&1 | tee "$GATE_TEST_LOG"
    # Count executed tests from the two summary forms the toolchain emits:
    #   Swift Testing:  "✔ Test run with 12 tests passed after 0.123 seconds."
    #   XCTest:         "Executed 12 tests, with 0 failures (0 unexpected) in …"
    # sed (not grep) so a no-match is not an error under `set -e`; awk prints 0
    # for an empty stream. Requiring the sum > 0 means that a "Test run with 0
    # tests" line, and no summary line at all, both fail the gate.
    swift_tests="$(sed -nE 's/.*Test run with ([0-9]+) tests?( in [0-9]+ suites?)? (passed|failed).*/\1/p' "$GATE_TEST_LOG" | awk '{ n += $1 } END { print n + 0 }')"
    xctest_tests="$(sed -nE 's/.*Executed ([0-9]+) tests?,.*/\1/p' "$GATE_TEST_LOG" | awk '{ n += $1 } END { print n + 0 }')"
    executed=$(( swift_tests + xctest_tests ))
    if [ "$executed" -le 0 ]; then
      echo "" >&2
      echo "FAIL: the -only-testing filter matched no tests — a targeted run that verifies nothing must not pass" >&2
      echo "      xcodebuild exited 0 but no test executed; log: $GATE_TEST_LOG" >&2
      echo "      Pitfall: Comux uses Swift Testing suites. Filter by the struct's" >&2
      echo "      TYPE NAME, not the @Suite(\"…\") display string — e.g." >&2
      echo "        -only-testing:DomainTests/QuotaMonitorTests" >&2
      echo "      (a display name matches nothing, silently)." >&2
      exit 1
    fi
    echo "== targeted run executed $executed test(s) (Swift Testing: $swift_tests, XCTest: $xctest_tests)"
  else
    xcodebuild test -scheme Comux -workspace Comux.xcworkspace \
      -destination 'platform=macOS,arch=arm64' -skipMacroValidation \
      SWIFT_ENABLE_EXPLICIT_MODULES=NO "${DD_ARGS[@]}" "${PROVENANCE_ARGS[@]}" "${EXTRA[@]}"
  fi
else
  xcodebuild build -scheme Comux -workspace Comux.xcworkspace \
    -destination 'platform=macOS,arch=arm64' -skipMacroValidation \
    "${CONFIG_ARGS[@]}" SWIFT_ENABLE_EXPLICIT_MODULES=NO "${DD_ARGS[@]}" "${PROVENANCE_ARGS[@]}" "${EXTRA[@]}"
fi
echo "GATE PASSED"
