#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

xcodebuild \
  -project "$REPO_ROOT/app/DictateMD.xcodeproj" \
  -scheme DictateMDUITests \
  -destination 'platform=macOS' \
  test
