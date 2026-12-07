#!/usr/bin/env bash
# Runs the encrypted-database tests against a SQLite3MultipleCiphers build.
#
# A pub workspace builds one sqlite for every package, chosen in the root
# pubspec. So this copies the workspace to a temporary directory, selects
# sqlite3mc there with `hooks: user_defines`, and runs
# test/encryption_test.dart. The workspace has a Flutter package, so it
# resolves with `flutter pub get`. QUERY_DOCTOR_EXPECT_SQLITE3MC makes the tests
# fail, rather than skip, if the build is not sqlite3mc.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$(cd ../.. && pwd)"
package="$(basename "$PWD")"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
(cd "$root" && git ls-files -co --exclude-standard | tar -cf - -T -) |
  tar -xf - -C "$work"
cat >> "$work/pubspec.yaml" <<'YAML'

hooks:
  user_defines:
    sqlite3:
      source: sqlite3mc
YAML

cd "$work"
flutter pub get >/dev/null
cd "packages/$package"
QUERY_DOCTOR_EXPECT_SQLITE3MC=1 dart test test/encryption_test.dart
