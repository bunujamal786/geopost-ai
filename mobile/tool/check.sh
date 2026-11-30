#!/bin/sh
# Pre-commit check (r5; A2: the two known infos went with the legacy code).
# Run from anywhere: mobile/tool/check.sh
# Passes only if every test passes AND `flutter analyze` reports no error,
# warning or info at all.
set -u
cd "$(dirname "$0")/.." || exit 2
out=$(mktemp)
if ! flutter test --suppress-analytics >"$out" 2>&1; then
  grep -E "\[E\]|Some tests failed" "$out" | head -20
  echo "CHECK FAILED: tests"; rm -f "$out"; exit 1
fi
tail -1 "$out"
flutter analyze --suppress-analytics >"$out" 2>&1
findings=$(grep -E "(error|warning|info) •" "$out")
rm -f "$out"
if [ -n "$findings" ]; then
  echo "$findings"; echo "CHECK FAILED: analyze"; exit 1
fi
echo "analyze ok (no issues)"
