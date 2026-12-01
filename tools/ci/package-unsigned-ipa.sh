#!/usr/bin/env bash
set -euo pipefail

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

[[ $# -eq 2 ]] || die "usage: $0 <input.xcarchive> <output.ipa>"
archive=$1
output=$2
[[ "$output" == *.ipa ]] || die "output must end in .ipa"
[[ ! -e "$output" ]] || die "output already exists"

shopt -s nullglob
apps=("$archive"/Products/Applications/*.app)
[[ ${#apps[@]} -eq 1 && -d "${apps[0]}" ]] || die "archive must contain one device app"
app=${apps[0]}
plist="$app/Info.plist"
plist_value() {
  /usr/libexec/PlistBuddy -c "Print :$1" "$plist"
}

[[ "$(plist_value CFBundlePackageType)" == APPL ]] || die "bundle is not an application"
[[ "$(plist_value CFBundleSupportedPlatforms:0)" == iPhoneOS ]] || die "bundle does not target iPhoneOS"
executable_name="$(plist_value CFBundleExecutable)"
[[ -n "$executable_name" && "$executable_name" != */* && -f "$app/$executable_name" ]] || die "missing bundle executable"
executable="$app/$executable_name"
[[ "$(xcrun lipo -archs "$executable")" == arm64 ]] || die "expected an ARM64-only executable"
build_info="$(xcrun vtool -show-build "$executable")"
[[ "$build_info" =~ platform[[:space:]]+IOS([[:space:]]|$) ]] || die "expected an iOS device Mach-O"

if [[ -e "$app/embedded.mobileprovision" || -e "$app/_CodeSignature" ]] ||
   codesign -dv "$executable" >/dev/null 2>&1; then
  die "expected an unsigned app without an embedded provisioning profile"
fi

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/Payload"
ditto "$app" "$stage/Payload/${app##*/}"
ditto -c -k --keepParent "$stage/Payload" "$stage/package.ipa"
unzip -tq "$stage/package.ipa"
mv "$stage/package.ipa" "$output"
