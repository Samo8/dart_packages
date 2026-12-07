#!/usr/bin/env bash
# Builds the example as a release APK and fails if the inspector's code is
# in it: the store, the recorder, the overlay and the screens must all be
# left out of release builds.
set -euo pipefail
cd "$(dirname "$0")/../example"

flutter build apk --release --target-platform android-arm64
apk=build/app/outputs/flutter-apk/app-release.apk
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
unzip -q "$apk" 'lib/arm64-v8a/libapp.so' -d "$work"
snapshot="$work/lib/arm64-v8a/libapp.so"

# Sanity check: the example's own code is there.
strings "$snapshot" | grep -q RecipesScreen

found=0
for name in InspectorStore RunRecorder QueryDoctorOverlay StatementsScreen \
  StatementScreen TablesTab TableScreen; do
  if strings "$snapshot" | grep -q "$name"; then
    echo "Found $name in the release build" >&2
    found=1
  fi
done
exit "$found"
