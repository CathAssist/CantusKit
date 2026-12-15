#!/usr/bin/env bash
# Generate the platform shell outside the packages. Keep the same relative
# paths as tool/acceptance so all package dependencies resolve locally.
set -euo pipefail
cd "$(dirname "$0")/.."
target=${1:-}
case "$target" in
  android|ios|macos) platform=$target ;;
  linux-aot) platform=linux ;;
  *) echo "Usage: $0 android|ios|macos|linux-aot" >&2; exit 2 ;;
esac
app="build/cantus_$platform"
flutter create --empty --no-pub --platforms="$platform" \
  --project-name=cantus_acceptance "$app"
mkdir -p "$app/assets"
cp tool/acceptance/pubspec.yaml "$app/"
cp tool/acceptance/lib/{main,accompaniment}.dart "$app/lib/"
cp packages/cantus_core/example/morning.musicxml "$app/assets/"
cd "$app"
flutter pub get ${PUB_OFFLINE:+--offline}
case "$target" in
  android)
    flutter build apk --release --no-pub --target-platform=android-arm,android-arm64,android-x64
    product=build/app/outputs/flutter-apk/app-release.apk ;;
  ios)
    flutter build ios --release --no-pub --no-codesign
    product=build/ios/iphoneos/Runner.app ;;
  macos)
    flutter build macos --release --no-pub
    product=build/macos/Build/Products/Release/cantus_acceptance.app ;;
  linux-aot)
    # Exercise the release compiler and bundled resources without GTK or
    # a desktop runner. There is no built-in Linux audio device.
    flutter assemble --output=build -dTargetPlatform=linux-x64 \
      -dBuildMode=release -dTargetFile=lib/main.dart -dTreeShakeIcons=true \
      release_bundle_linux-x64_assets
    test -s build/lib/libapp.so
    product=build/flutter_assets ;;
esac
python3 ../../tool/check_bundle.py "$target" "$product"
