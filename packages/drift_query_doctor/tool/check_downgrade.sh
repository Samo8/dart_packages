#!/usr/bin/env bash
# Resolves every dependency to its lowest allowed version, then analyzes and
# tests, so the constraints in pubspec.yaml stay honest. Restores the latest
# versions afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$(cd ../.. && pwd)"

trap '(cd "$root" && flutter pub upgrade >/dev/null)' EXIT
(cd "$root" && flutter pub downgrade)
dart analyze --fatal-infos
dart test
