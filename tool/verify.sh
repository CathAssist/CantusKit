#!/usr/bin/env bash
# Set PUB_OFFLINE=1 after warming the Flutter SDK and pub caches.
set -euo pipefail
cd "$(dirname "$0")/.."
check_format() {
  local dirs=(lib test)
  for dir in bin example hook tool benchmark; do
    if [[ -d "$dir" ]]; then dirs+=("$dir"); fi
  done
  dart format --output=none --set-exit-if-changed "${dirs[@]}"
}

python3 -B tool/test_packaging.py
flutter --version
for package in packages/cantus_core packages/cantus_playback tool/mxl_audit; do
  (
    cd "$package"
    dart pub get ${PUB_OFFLINE:+--offline}
    check_format
    dart analyze --fatal-infos
    dart test --reporter expanded
  )
done
for package in packages/cantus_flutter packages/cantus_pdf tool/acceptance demo; do
  (
    cd "$package"
    flutter pub get ${PUB_OFFLINE:+--offline}
    check_format
    flutter analyze --no-pub
    flutter test --no-pub --reporter expanded
  )
done
cd tool/acceptance
flutter test --no-pub --reporter expanded \
  --dart-define=COPIES="${COPIES:-256}" \
  --dart-define=MAX_RSS_MIB="${MAX_RSS_MIB:-0}" benchmark/long_score.dart
