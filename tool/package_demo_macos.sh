#!/usr/bin/env bash
# Build and notarize the macOS demo. The Flutter acceptance host uses package.sh.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
kenahan_team=9N2X3NEXD7
kenahan_profile=CantusKit-Kenahan
team=${MACOS_TEAM_ID:-$kenahan_team}
profile=${NOTARY_PROFILE:-$kenahan_profile}
keychain="$HOME/Library/Keychains/login.keychain-db"

usage() {
  cat <<'HELP'
Usage: tool/package_demo_macos.sh --setup-notary APPLE_ID
       tool/package_demo_macos.sh
       tool/package_demo_macos.sh --resume BUILD_DIRECTORY

Setup writes a validated notarytool profile to the local login keychain.
Run without options to build, sign, submit to Apple, verify and export a DMG.
See demo/README.md for signing, version and dependency settings.
HELP
}

fail() { echo "$*" >&2; exit 1; }

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  --setup-notary)
    [[ $# == 2 && $2 == ?*@?* ]] || { usage >&2; exit 2; } ;;
  --resume) [[ $# == 2 ]] || { usage >&2; exit 2; } ;;
  '') [[ $# == 0 ]] || { usage >&2; exit 2; } ;;
  *) usage >&2; exit 2 ;;
esac

[[ $team =~ ^[A-Z0-9]{10}$ ]] || fail "无效的 MACOS_TEAM_ID。"
[[ $team == "$kenahan_team" || $profile != "$kenahan_profile" ]] ||
  fail "团队 $team 需要独立的 NOTARY_PROFILE，不能使用 $kenahan_profile。"
[[ $(uname -s) == Darwin ]] || fail "打包需要 macOS。"
if [[ ${1:-} == --setup-notary ]]; then
  echo "Apple 公证配置 · 团队 $team · 本机登录钥匙串 $profile"
  echo '请在下方 Apple 提示处输入 App 专用密码。输入时不显示字符。'
  exec xcrun notarytool store-credentials "$profile" --keychain "$keychain" \
    --apple-id "$2" --team-id "$team" --validate
fi

demo="$root/demo"
output="$root/build/demo-macos"
venv="$output/venv"
auth=(--keychain "$keychain" --keychain-profile "$profile")
requirement="anchor apple generic and certificate leaf[subject.OU] = \"$team\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
app=CantusKit.app
image=installer.dmg
work=

if [[ ${1:-} == --resume ]]; then
  work=$(cd -- "$2" && pwd -P)
  [[ ${work%/*} == "$output" && ${work##*/} == run.* && -d "$work/$app" ]] ||
    fail "请指定脚本生成的 build/demo-macos/run.* 目录。"
else
  build=${BUILD_NUMBER:-$(git -C "$root" rev-list --count HEAD)}
  [[ $build =~ ^[1-9][0-9]*$ ]] || fail "BUILD_NUMBER 应为正整数。"
fi

command -v syspolicy_check >/dev/null || fail "打包主机需要提供 syspolicy_check。"
diskutil image attach --help >/dev/null 2>&1 || fail "打包主机需要支持 diskutil image。"
python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' || fail "需要 Python 3.11 或更新版本。"

# An existing signed image can be checked without the signing key or dmgbuild.
if [[ -z $work || ! -f $work/$image ]]; then
  identity=$(security find-identity -v -p codesigning |
    awk -v team="$team" -v sha="${MACOS_SIGN_IDENTITY:-}" '
      /"Developer ID Application: / && index($0, "(" team ")\"") &&
        (!sha || $2 == toupper(sha)) { print $2 }')
  [[ $identity =~ ^[A-F0-9]{40}$ ]] ||
    fail "团队 $team 需要唯一可用的 Developer ID Application 证书和私钥。多张证书时请指定 MACOS_SIGN_IDENTITY 的 SHA-1。"
  xcrun notarytool history "${auth[@]}" --output-format json >/dev/null ||
    fail "无法访问 Apple 公证服务。请检查网络和钥匙串配置 $profile，首次运行请先用 --setup-notary。"
  [[ -x $venv/bin/python ]] || python3 -m venv "$venv"
  "$venv/bin/python" -m pip install --disable-pip-version-check --only-binary=:all: \
    dmgbuild==2.0.0 ds-store==1.3.4 mac-alias==2.2.4
fi

check_app() {
  local bundle=$1 file
  local assets="$bundle/Contents/Frameworks/App.framework/Resources/flutter_assets/assets"
  codesign --verify --deep --strict -R="$requirement and identifier \"org.cathassist.cantusDemo\"" "$bundle"
  python3 "$root/tool/check_bundle.py" macos "$bundle"
  for file in "$demo"/assets/*.musicxml "$demo"/assets/DemoSans.otf "$demo"/assets/OFL.txt; do
    cmp "$file" "$assets/${file##*/}"
  done
}

# Persist each submission ID before waiting. A network interruption must not
# cause a rebuild or a duplicate submission of an already uploaded artifact.
notarize() {
  local target=$1 upload=$2 name=$3 id
  if xcrun stapler validate "$target" >/dev/null 2>&1; then return; fi
  if [[ ! -s $name.submit.json ]]; then
    if [[ $target == "$app" ]]; then
      ditto -c -k --sequesterRsrc --keepParent "$target" "$upload"
    fi
    echo "提交 Apple 公证 · $upload"
    xcrun notarytool submit "$upload" "${auth[@]}" --no-wait --output-format json > "$name.tmp"
    plutil -extract id raw "$name.tmp" >/dev/null
    mv "$name.tmp" "$name.submit.json"
  fi
  id=$(plutil -extract id raw "$name.submit.json")
  echo "等待 Apple 公证 · $target · $id"
  if ! xcrun notarytool wait "$id" "${auth[@]}" --output-format json > "$name.result.json" ||
     [[ $(plutil -extract status raw "$name.result.json") != Accepted ]]; then
    xcrun notarytool log "$id" "$name.log.json" "${auth[@]}" || true
    fail "公证未通过或等待中断，请查看 $work 下的 $name.*.json。"
  fi
  xcrun stapler staple "$target"
  xcrun stapler validate "$target"
}

if [[ -z $work ]]; then
  cd "$demo"
  echo "构建 CantusKit · $build"
  flutter pub get ${PUB_OFFLINE:+--offline}
  flutter analyze --no-pub
  flutter test --no-pub --reporter expanded
  flutter build macos --release --no-pub --build-number="$build"

  work=$(mktemp -d "$output/run.XXXXXX")
  ditto --norsrc "build/macos/Build/Products/Release/$app" "$work/$app"
  cd "$work"
  for framework in "$app"/Contents/Frameworks/*.framework; do
    codesign --force --options runtime --timestamp --sign "$identity" "$framework"
  done
  codesign --force --options runtime --timestamp --sign "$identity" \
    --entitlements "$demo/macos/Runner/Release.entitlements" "$app"
  [[ $(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist") == "$build" ]] ||
    fail "实际构建号与请求值不一致。"
fi

cd "$work"
echo "公证和打包工作目录 · $work"
check_app "$app"
notarize "$app" CantusKit.zip app
spctl --assess --type execute --verbose=4 "$app"

if [[ ! -f $image ]]; then
  xcrun swift "$root/tool/macos/installer.swift"
  "$venv/bin/dmgbuild" -s "$root/tool/macos/installer.py" CantusKit staging.dmg
  codesign --timestamp --sign "$identity" --identifier org.cathassist.cantusDemo.dmg staging.dmg
  mv staging.dmg "$image"
fi
codesign --verify --strict -R="$requirement and identifier \"org.cathassist.cantusDemo.dmg\"" "$image"
notarize "$image" "$image" dmg
spctl --assess --type open --context context:primary-signature --verbose=4 "$image"
hdiutil verify "$image"

mount="$work/mounted"
mkdir -p "$mount"
diskutil image attach --readOnly --nobrowse --mountPoint "$mount" "$image"
trap 'diskutil eject "$mount"' EXIT
[[ $(readlink "$mount/Applications") == /Applications && -s "$mount/.DS_Store" &&
   -s "$mount/.background.tiff" && -s "$mount/.VolumeIcon.icns" ]] || fail "安装窗口资源不完整。"
check_app "$mount/$app"
cmp "$app/Contents/CodeResources" "$mount/$app/Contents/CodeResources"
xcrun stapler validate "$mount/$app"
spctl --assess --type execute --verbose=4 "$mount/$app"
syspolicy_check distribution "$mount/$app"
diskutil eject "$mount"
trap - EXIT

plist="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
number=$(plutil -extract CFBundleVersion raw "$plist")
arch=$(lipo -archs "$app/Contents/MacOS/CantusKit" | tr ' ' '-')
file="CantusKit-$version-$number-macOS-$arch-signed.dmg"
cp "$image" "$file"
shasum -a 256 "$file" > "$file.sha256"
mv "$file" "$file.sha256" "$output/"
cd "$output"
shasum -a 256 -c "$file.sha256"
echo "已完成 · $output/$file"
