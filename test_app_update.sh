#!/bin/bash
# Read-only Sparkle checks against a loopback mirror, with no external installation.
set -euo pipefail
cd "$(dirname "$0")"
feed="${1:?Pass a signed appcast.xml}"
tmp=$(mktemp -d /private/tmp/mini-update-test.XXXXXX)
cleanup() {
    if [[ -n "${server:-}" ]]; then
        kill "$server" 2>/dev/null || true
        wait "$server" 2>/dev/null || true
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT
cp "$feed" "$tmp/appcast.xml"
cp "$(dirname "$feed")"/MiniCalendar-*-Universal.zip "$tmp/archive.zip"
python3 - "$tmp" <<'PY' &
import http.server, sys, pathlib
root = pathlib.Path(sys.argv[1])
data = (root/'appcast.xml').read_bytes()
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        scenario, source, path = self.path.split('/',3)[1:]
        with (root/scenario).open('a') as log:
            print(source if path == "appcast.xml" else source+"-archive",file=log)
        if scenario in ("offline","background") or (source=="updates" and scenario=="fallback"):
            self.send_error(401)
        elif path != "appcast.xml" and source == "updates":
            self.send_error(503)
        else:
            feed = path == "appcast.xml"
            blob = data if feed else (root/'archive.zip').read_bytes()
            if scenario=="tampered" and source=="updates":
                blob = data.replace(b'<title>',b'<title>invalid')
            self.send_response(200)
            self.send_header("Content-Type","application/xml" if feed else "application/zip")
            self.send_header("Content-Length",str(len(blob)))
            self.end_headers()
            self.wfile.write(blob)
with http.server.HTTPServer(('127.0.0.1', 0), Handler) as server:
    (root/'port').write_text(str(server.server_port))
    server.serve_forever()
PY
server=$!
app="$tmp/MiniCalendar.app/Contents"
mkdir -p "$app/MacOS"
swiftc -parse-as-library -module-cache-path "$tmp/cache" -F Vendor/Sparkle -framework Sparkle \
    -Xlinker -rpath -Xlinker "$PWD/Vendor/Sparkle" MiniCalendar/Services/{DistributionHost,AppUpdateService}.swift \
    Tests/UpdateProbe.swift -o "$app/MacOS/MiniCalendar"
info="$app/Info.plist"
cp .build/Build/Products/Release/MiniCalendar.app/Contents/Info.plist "$info"
[[ "$(plutil -extract SUEnableAutomaticChecks raw "$info")" == true ]]
build=$(plutil -extract CFBundleVersion raw "$info")
for mode in edge current fallback tampered offline background download; do
    version=$((build - 1))
    if [[ "$mode" == current ]]; then version=$build; fi
    plutil -replace CFBundleVersion -string "$version" "$info"
    "$app/MacOS/MiniCalendar" "$mode" "http://127.0.0.1:$(cat "$tmp/port")/$mode/" -SUEnableAutomaticChecks NO
    case "$mode" in
        edge|current) expected=updates ;;
        download) expected=updates,updates-archive,github,github-archive ;;
        *) expected=updates,github ;;
    esac
    [[ "$(paste -sd, "$tmp/$mode")" == "$expected" ]]
    echo "PASS: $mode ($expected)"
done
