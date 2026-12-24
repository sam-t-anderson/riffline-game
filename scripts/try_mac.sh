#!/bin/bash
# The packed game on a Mac that has nothing of ours: unpacks it, has it check itself (importing a song included), and
# opens it in a window, where it takes a picture of every screen.
#
#     bash scripts/try_mac.sh Riffline-0.1.2-macos-arm64.zip song.m4a
set -e
zip="$1"; song="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; pictures="$PWD/pictures"
sw_vers
export HOME; HOME="$(mktemp -d)"
ditto -x -k "$zip" "$HOME"
app="$HOME/Riffline/Riffline.app"
ls "$HOME/Riffline"
codesign --verify --strict "$app" && echo "its seal is whole"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
"$app/Contents/MacOS/Riffline" --headless --audio-driver Dummy -- "--self-check=$HOME/report.json" "--self-check-song=$song" > "$HOME/said.txt" 2>&1 || true
/usr/bin/python3 - "$HOME/report.json" <<'P' || { tail -40 "$HOME/said.txt"; exit 1; }
import json, sys
report = json.load(open(sys.argv[1], encoding="utf-8"))
for c in report["checks"]:
    print("  " + ("ok  " if c["ok"] else "FAIL"), c["name"], c["detail"])
sys.exit(0 if report["ok"] else 1)
P
# (perl: macOS has no timeout command)
perl -e 'alarm 300; exec @ARGV' "$app/Contents/MacOS/Riffline" -- "--screenshots=$pictures" > "$HOME/window.txt" 2>&1 || { tail -40 "$HOME/window.txt"; exit 1; }
grep -m 3 -i "opengl\|metal\|angle" "$HOME/window.txt" || true
echo "$(ls "$pictures" | wc -l) pictures"
if grep -A3 "SCRIPT ERROR" "$HOME/window.txt"; then exit 1; fi
# As a browser leaves it: what macOS says the first time it's opened (nothing here fails, it's to look at).
chmod -R u+w "$app"  # (the models are read-only, and couldn't be marked)
xattr -r -w com.apple.quarantine "0081;$(printf %x "$(date +%s)");Safari;" "$app"
spctl --status || true
spctl --assess --type execute -vv "$app" 2>&1 || true
open "$app" 2>&1 || true
sleep 12
/usr/sbin/screencapture -x "$pictures/first-open.png" || true
if pgrep -f "$app/Contents/MacOS/Riffline" > /dev/null; then echo "downloaded, it opens at once"; pkill -f "$app/Contents/MacOS/Riffline"; else echo "downloaded, macOS holds it back"; fi
