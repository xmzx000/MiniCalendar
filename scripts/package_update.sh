#!/bin/bash
# Prepare a signed ZIP and feed in a fresh directory, without publishing them.
set -euo pipefail
cd "$(dirname "$0")/.."
tools="${SPARKLE_BIN:?Set SPARKLE_BIN to the Sparkle release bin directory}"
account="MiniCalendar-xmzx000"
app="${1:-.build/Build/Products/Release/MiniCalendar.app}"
info="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$(plutil -extract SUPublicEDKey raw "$info")" == "$("$tools/generate_keys" --account "$account" -p)" ]] || {
    echo "App public key does not match signing identity" >&2
    exit 1
}
codesign --verify --deep --strict "$app"
archs=" $(lipo -archs "$app/Contents/MacOS/MiniCalendar") "
[[ "$archs" == *" arm64 "* && "$archs" == *" x86_64 "* ]]
mkdir -p output/updates
stage=$(mktemp -d "output/updates/v$version.XXXXXX")
archive="$stage/MiniCalendar-$version-Universal.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
"$tools/generate_appcast" --account "$account" \
    --download-url-prefix "https://github.com/xmzx000/MiniCalendar/releases/download/v$version/" "$stage"
"$tools/sign_update" --account "$account" --verify "$stage/appcast.xml"
signature=$(xmllint --xpath 'string(//enclosure/@*[local-name()="edSignature"])' "$stage/appcast.xml")
"$tools/sign_update" --account "$account" --verify "$archive" "$signature"
# Overlay only the update files so the current holiday data and older
# downloads in the Pages project are never replaced by a local snapshot.
site="$stage/edgeone"
mkdir -p "$site/updates/v$version"
cp HolidayDataDistribution/edgeone.json "$site/"
cp "$stage/appcast.xml" "$site/updates/"
cp "$archive" "$site/updates/v$version/"
echo "Verified GitHub assets in $stage and EdgeOne overlay in $site"
