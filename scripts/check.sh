#!/usr/bin/env bash
# Runs project gates. Default: every step. Pass step names to run a subset.
# Usage:
#   ./scripts/check.sh                     # all steps (incl. build)
#   ./scripts/check.sh --no-build          # all except build
#   ./scripts/check.sh format lint         # only those steps
#   ./scripts/check.sh test --coverage     # unit, integration, pipeline E2E + llvm-cov
# Steps: shellcheck resolve format lint boundaries test build
# GitHub Actions runs each step as its own job (CI=true disables code signing).
set -euo pipefail
cd "$(dirname "$0")/.."

PKG="StudyTrackerKit"
SRC="$PKG/Sources"
APP="StudyTracker"
SCHEME="StudyTracker"
BUILD=1
COVERAGE=0
STEPS=()

for arg in "$@"; do
  case "$arg" in
    --no-build) BUILD=0 ;;
    --coverage) COVERAGE=1 ;;
    -h|--help)
      sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    -*)
      echo "Unknown option: $arg" >&2
      exit 2
      ;;
    *) STEPS+=("$arg") ;;
  esac
done

# Prefer the SPEC layout (project at repo root); fall back to the nested Xcode template path.
if [ -d "StudyTracker.xcodeproj" ]; then
  PROJECT="StudyTracker.xcodeproj"
elif [ -d "StudyTracker/StudyTracker.xcodeproj" ]; then
  PROJECT="StudyTracker/StudyTracker.xcodeproj"
else
  PROJECT="StudyTracker.xcodeproj"
fi

step() { printf '\n==> %s\n' "$1"; }
need() { command -v "$1" >/dev/null 2>&1 || { echo "Missing tool: $1 ($2)"; exit 2; }; }

run_shellcheck() {
  step "ShellCheck"
  need shellcheck "brew install shellcheck"
  local shell_files=(scripts/check.sh)
  [ -f .cursor/hooks/check-on-stop.sh ] && shell_files+=(.cursor/hooks/check-on-stop.sh)
  shellcheck -x "${shell_files[@]}"
}

run_resolve() {
  step "Swift package resolve"
  need swift "install Xcode and its command line tools"
  swift package resolve --package-path "$PKG"
  if command -v git >/dev/null 2>&1 && [ -d .git ]; then
    if ! git diff --quiet -- "$PKG/Package.resolved"; then
      echo "Package.resolved changed after resolve. Commit the lockfile or restore it."
      git diff -- "$PKG/Package.resolved"
      exit 1
    fi
  fi
  echo "OK"
}

run_format() {
  step "Format check (swift-format)"
  need swift "install Xcode and its command line tools"
  swift format lint --strict --recursive "$SRC" "$PKG/Tests" "$APP"
}

run_lint() {
  step "Lint (SwiftLint)"
  need swiftlint "brew install swiftlint"
  swiftlint --strict
}

run_boundaries() {
  # A text check, because SwiftPM may let a target import a module it only reaches
  # transitively. Limitation: a form like "import struct Foundation.URL" is flagged.
  step "Import boundaries"
  local violations=0
  local SYSTEM_FRAMEWORKS="AppKit|ApplicationServices|CoreGraphics|AVFoundation|Vision|ScreenCaptureKit|CoreImage|CoreMedia|CoreVideo"

  check_imports() {
    local target="$1" allowed="$2" dir="$SRC/$1" bad
    [ -d "$dir" ] || return 0
    bad=$(grep -rEn '^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)?((public|internal|package|private|fileprivate)[[:space:]]+)?import[[:space:]]+[A-Za-z_]+' \
            "$dir" --include='*.swift' \
          | grep -Ev "import[[:space:]]+($allowed)([[:space:].]|$)" || true)
    if [ -n "$bad" ]; then
      echo "BOUNDARY VIOLATION in $target (allowed imports: ${allowed//|/, }):"
      echo "$bad"
      violations=1
    fi
  }

  check_imports StudyCore     "Foundation"
  check_imports StudyStorage  "Foundation|GRDB|StudyCore"
  check_imports StudySignals  "Foundation|StudyCore|OSLog|os|$SYSTEM_FRAMEWORKS"
  check_imports StudyClassify "Foundation|StudyCore|OSLog"
  check_imports StudySession  "Foundation|StudyCore|OSLog"
  check_imports StudyLLM      "Foundation|StudyCore|OSLog"
  check_imports EvalClassifier "Foundation|StudyCore|StudyClassify|StudyLLM"

  # Logic must read time through TimeSource or an injected Clock, never directly.
  local direct_time
  direct_time=$(grep -rEn '\bDate\(\)|Date\.now' "$SRC" --include='*.swift' \
                | grep -v 'StudyCore/TimeSource.swift' || true)
  if [ -n "$direct_time" ]; then
    echo "BOUNDARY VIOLATION: direct clock read outside StudyCore/TimeSource.swift (inject TimeSource):"
    echo "$direct_time"
    violations=1
  fi

  if [ "$violations" -ne 0 ]; then
    echo "Boundary check failed. The design is wrong, not the check. Ask before editing this script."
    exit 1
  fi
  echo "OK"
}

run_coverage_report() {
  need xcrun "install Xcode and its command line tools"
  local bin_dir profile binary
  bin_dir="$(swift build --package-path "$PKG" --show-bin-path)"
  profile="$(find "$bin_dir" -name '*.profdata' 2>/dev/null | head -n 1 || true)"
  if [ -z "$profile" ]; then
    echo "No .profdata found under $bin_dir; coverage data missing."
    exit 1
  fi

  binary=""
  if [ -x "$bin_dir/StudyTrackerKitPackageTests.xctest/Contents/MacOS/StudyTrackerKitPackageTests" ]; then
    binary="$bin_dir/StudyTrackerKitPackageTests.xctest/Contents/MacOS/StudyTrackerKitPackageTests"
  else
    binary="$(find "$bin_dir" -path '*.xctest/Contents/MacOS/*' -type f 2>/dev/null | head -n 1 || true)"
  fi
  if [ -z "$binary" ] || [ ! -x "$binary" ]; then
    echo "Could not locate the test binary under $bin_dir for llvm-cov."
    exit 1
  fi

  local out_dir="coverage"
  mkdir -p "$out_dir"
  echo "Coverage report (sources under $SRC):"
  xcrun llvm-cov report "$binary" \
    -instr-profile="$profile" \
    -ignore-filename-regex='(\.build/|Tests/|/checkouts/)' \
    | tee "$out_dir/report.txt"
  xcrun llvm-cov export "$binary" \
    -instr-profile="$profile" \
    -ignore-filename-regex='(\.build/|Tests/|/checkouts/)' \
    -format=lcov >"$out_dir/lcov.info"
  echo "Wrote $out_dir/report.txt and $out_dir/lcov.info"
}

run_test() {
  step "Tests (swift test: unit, integration, pipeline E2E)"
  need swift "install Xcode and its command line tools"
  if [ "$COVERAGE" -eq 1 ]; then
    swift test --package-path "$PKG" --enable-code-coverage
    run_coverage_report
  else
    swift test --package-path "$PKG"
  fi
}

run_build() {
  step "App build (xcodebuild)"
  need xcodebuild "install Xcode"
  if [ ! -d "$PROJECT" ]; then
    echo "Xcode project not found at StudyTracker.xcodeproj or StudyTracker/StudyTracker.xcodeproj."
    echo "Create it in Xcode (Phase 0), or run with --no-build."
    exit 1
  fi
  # GitHub Actions sets CI=true and has no Apple Development identity.
  local build_args=(-project "$PROJECT" -scheme "$SCHEME" -destination 'platform=macOS' -quiet build)
  if [ "${CI:-}" = "true" ]; then
    build_args+=(CODE_SIGNING_ALLOWED=NO)
  fi
  xcodebuild "${build_args[@]}"
}

if [ ${#STEPS[@]} -eq 0 ]; then
  STEPS=(shellcheck resolve format lint boundaries test)
  [ "$BUILD" -eq 1 ] && STEPS+=(build)
fi

for name in "${STEPS[@]}"; do
  case "$name" in
    shellcheck) run_shellcheck ;;
    resolve) run_resolve ;;
    format) run_format ;;
    lint) run_lint ;;
    boundaries) run_boundaries ;;
    test) run_test ;;
    build)
      if [ "$BUILD" -eq 0 ]; then
        echo "Skipping build (--no-build)."
      else
        run_build
      fi
      ;;
    *)
      echo "Unknown step: $name" >&2
      echo "Known steps: shellcheck resolve format lint boundaries test build" >&2
      exit 2
      ;;
  esac
done

printf '\nAll requested checks passed.\n'
