#!/usr/bin/env bash
# Runs every gate: shellcheck, package resolve, format, lint, import boundaries,
# unit tests, app build. GitHub Actions runs this same script (CI=true disables
# code signing on xcodebuild).
# Usage: ./scripts/check.sh [--no-build]
#   --no-build  skip the xcodebuild step for a faster inner loop (the full run is required before "done")
set -euo pipefail
cd "$(dirname "$0")/.."

PKG="StudyTrackerKit"
SRC="$PKG/Sources"
APP="StudyTracker"
SCHEME="StudyTracker"
BUILD=1
[ "${1:-}" = "--no-build" ] && BUILD=0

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

need swift "install Xcode and its command line tools"
need swiftlint "brew install swiftlint"
need shellcheck "brew install shellcheck"
[ "$BUILD" -eq 1 ] && need xcodebuild "install Xcode"

# ----------------------------------------------------------- 0. shellcheck
step "ShellCheck"
shell_files=(scripts/check.sh)
[ -f .cursor/hooks/check-on-stop.sh ] && shell_files+=(.cursor/hooks/check-on-stop.sh)
shellcheck -x "${shell_files[@]}"

# --------------------------------------------------------------- 1. deps
# Resolve against the committed lockfile; fail if resolve rewrites it.
step "Swift package resolve"
swift package resolve --package-path "$PKG"
if command -v git >/dev/null 2>&1 && [ -d .git ]; then
  if ! git diff --quiet -- "$PKG/Package.resolved"; then
    echo "Package.resolved changed after resolve. Commit the lockfile or restore it."
    git diff -- "$PKG/Package.resolved"
    exit 1
  fi
fi
echo "OK"

# ---------------------------------------------------------------- 2. format
step "Format check (swift-format)"
swift format lint --strict --recursive "$SRC" "$PKG/Tests" "$APP"

# ----------------------------------------------------------------- 3. lint
step "Lint (SwiftLint)"
swiftlint --strict

# ------------------------------------------------------- 4. import boundaries
# A text check, because SwiftPM may let a target import a module it only reaches
# transitively. Limitation: a form like "import struct Foundation.URL" is flagged.
step "Import boundaries"
violations=0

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

SYSTEM_FRAMEWORKS="AppKit|ApplicationServices|CoreGraphics|AVFoundation|Vision|ScreenCaptureKit|CoreImage|CoreMedia|CoreVideo"
check_imports StudyCore     "Foundation"
check_imports StudyStorage  "Foundation|GRDB|StudyCore"
check_imports StudySignals  "Foundation|StudyCore|OSLog|os|$SYSTEM_FRAMEWORKS"
check_imports StudyClassify "Foundation|StudyCore|OSLog"
check_imports StudySession  "Foundation|StudyCore|OSLog"
check_imports StudyLLM      "Foundation|StudyCore|OSLog"
check_imports EvalClassifier "Foundation|StudyCore|StudyClassify|StudyLLM"

# Logic must read time through TimeSource or an injected Clock, never directly.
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

# ---------------------------------------------------------------- 5. tests
step "Unit tests (swift test)"
swift test --package-path "$PKG"

# ---------------------------------------------------------------- 6. build
if [ "$BUILD" -eq 1 ]; then
  step "App build (xcodebuild)"
  if [ ! -d "$PROJECT" ]; then
    echo "Xcode project not found at StudyTracker.xcodeproj or StudyTracker/StudyTracker.xcodeproj."
    echo "Create it in Xcode (Phase 0), or run with --no-build."
    exit 1
  fi
  # GitHub Actions sets CI=true and has no Apple Development identity.
  build_args=(-project "$PROJECT" -scheme "$SCHEME" -destination 'platform=macOS' -quiet build)
  if [ "${CI:-}" = "true" ]; then
    build_args+=(CODE_SIGNING_ALLOWED=NO)
  fi
  xcodebuild "${build_args[@]}"
fi

printf '\nAll checks passed.\n'
