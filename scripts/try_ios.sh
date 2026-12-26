#!/bin/bash
# Tries the iOS app in a simulated iPad and a simulated iPhone (.github/workflows/ios.yml), on a Mac with Xcode:
#   bash scripts/try_ios.sh Riffline.app <folder for pictures and logs> [iPad or iPhone: only that one]
# It checks itself, hears a make-believe MIDI keyboard, lights up a make-believe Launchpad, is played by the test bot and
# shows every screen. What only a real one can tell: how fast it draws, how late its sound is, its microphone, and what
# a screen reader hears (the simulated one has none: see ios.yml).
app="$1"; out="$2"; only="$3"; mkdir -p "$out"; failed=0; crashed=0
id=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$app/Info.plist")
piano="$(mktemp -d)/fake_piano"
# (iOS lets only programs that may make sound in the background be a MIDI instrument)
/usr/libexec/PlistBuddy -c "Add CFBundleIdentifier string org.riffline.fakepiano" -c "Add UIBackgroundModes array" -c "Add UIBackgroundModes:0 string audio" "$piano.plist" > /dev/null
xcrun -sdk iphonesimulator clang -fobjc-arc -target "$(uname -m)-apple-ios15.0-simulator" plugins/apple/tests/fake_piano.m \
  -framework Foundation -framework CoreMIDI "-Wl,-sectcreate,__TEXT,__info_plist,$piano.plist" -o "$piano" && codesign -s - "$piano" || exit 1

run() {  # name, seconds at most, the file or folder that it leaves behind, then the game's switches
  # (An app on iOS doesn't close itself: once its file is there, or its folder has stopped growing, it's closed from here.)
  local name="$1" most="$2" left="$3" from=$SECONDS size=0 grew=$SECONDS now; shift 3
  rm -rf "$left"
  xcrun simctl launch --console-pty --terminate-running-process "$sim" "$id" --accessibility disabled -- "$@" > "$to/$name-log.txt" 2>&1 & local app_run=$!
  while kill -0 $app_run 2> /dev/null; do
    sleep 1
    now=$(find "$left" -type f 2> /dev/null | wc -l)
    [ "$now" -gt "$size" ] && { size=$now; grew=$SECONDS; }
    if [ -f "$left" ] && [ $((SECONDS - grew)) -ge 2 ]; then break; fi
    if [ -d "$left" ] && [ "$now" -ge 30 ] && [ $((SECONDS - grew)) -ge 15 ]; then break; fi
    if [ $((SECONDS - from)) -ge "$most" ]; then
      echo "FAIL $name: still going after $most s"; failed=1; xcrun simctl io "$sim" screenshot "$to/$name.png" > /dev/null 2>&1; break
    fi
  done
  xcrun simctl terminate "$sim" "$id" > /dev/null 2>&1; kill $app_run 2> /dev/null; wait $app_run 2> /dev/null
  echo "== $name: $((SECONDS - from)) s"
  if grep -q -E "SCRIPT ERROR|handle_crash|Program crashed" "$to/$name-log.txt"; then echo "FAIL $name: it crashed, or a script error"; grep -m 3 -A8 -E "SCRIPT ERROR|handle_crash|Program crashed" "$to/$name-log.txt"; failed=1; crashed=1; fi
}

try() {  # kind of device
  local kind="$1"
  sim=$(xcrun simctl list devices available -j | /usr/bin/python3 -c "
import json, re, sys
found = [(tuple(map(int, re.findall(r'\d+', k.rsplit('iOS', 1)[1]))), d['name'], d['udid']) for k, v in json.load(sys.stdin)['devices'].items() if '.iOS-' in k for d in v if d['name'].startswith('$kind')]
newest = max(f[0] for f in found); print(next(f[2] for f in found if f[0] == newest))")
  to="$out/$kind"; mkdir -p "$to"
  xcrun simctl boot "$sim"; xcrun simctl bootstatus "$sim" -b > /dev/null
  echo "=== $(xcrun simctl list devices booted | grep "$sim")"
  xcrun simctl install "$sim" "$app" || { failed=1; return; }
  xcrun simctl privacy "$sim" grant microphone "$id"
  xcrun simctl launch "$sim" "$id" --accessibility disabled > /dev/null; sleep 12  # as a player starts it, but for that
  xcrun simctl io "$sim" screenshot "$to/opens.png" > /dev/null 2>&1; xcrun simctl terminate "$sim" "$id" || { echo "FAIL opens: it closed"; failed=1; }
  files="$(xcrun simctl get_app_container "$sim" "$id" data)/Documents"
  perl -e 'alarm 280; exec @ARGV' xcrun simctl spawn "$sim" "$piano" > "$to/piano.txt" 2>&1 & local playing=$!
  for i in $(seq 1 80); do grep -q "^client" "$to/piano.txt" && break; sleep 1; done
  run checks-itself 180 "$files/check.json" --self-check=user://check.json --self-check-midi --self-check-undrawn
  kill $playing 2> /dev/null; wait $playing 2> /dev/null; sort "$to/piano.txt" | uniq -c | head
  grep -q "lights: f0 00 20 29 02 0d 0e 01 f7" "$to/piano.txt" || { echo "FAIL: the Launchpad got no lights"; failed=1; }
  cp "$files/check.json" "$to/" && /usr/bin/python3 - "$to/check.json" <<'P' || { failed=1; tail -40 "$to/checks-itself-log.txt"; }
import json, sys
report = json.load(open(sys.argv[1], encoding="utf-8"))
for c in report["checks"]:
    print("  " + ("ok  " if c["ok"] else "FAIL"), c["name"], c["detail"])
sys.exit(0 if report["ok"] else 1)
P
  for part in $2; do
    # (GitHub's Macs sometimes stand still for seconds, and what's played meanwhile is lost. A real fault fails every time; a crash counts even once.)
    local before=$failed good=""
    for go in 1 2 3; do
      failed=$before; run "play-$part" 150 "$files/play.json" "--playtest=$part" --playtest-skill=good --playtest-fail=normal --playtest-undrawn --playtest-out=user://play.json
      cp "$files/play.json" "$to/play-$part.json" && python3 scripts/check_playtest.py "$to/play-$part.json" "$part" good --slow && [ $failed = "$before" ] && { good=1; break; }
      echo "play-$part, go $go of 3: not good enough; the longest standstill was $(/usr/bin/python3 -c "import json, sys; print(*(r['frame_ms']['max'] for r in json.load(open(sys.argv[1])).values()))" "$to/play-$part.json" 2> /dev/null) ms"
    done
    [ -n "$good" ] || { echo "FAIL play-$part: three times"; failed=1; tail -20 "$to/play-$part-log.txt"; }
  done
  run screens 600 "$files/shots" --screenshots=user://shots
  cp -R "$files/shots" "$to/screens"; echo "$(ls "$to/screens" | wc -l) screens"; [ "$(ls "$to/screens" | wc -l)" -ge 30 ] || { echo "FAIL screens"; failed=1; }
  xcrun simctl shutdown "$sim"
}

[ "$only" = iPhone ] || try iPad "keys drums pads guitar vocals"
[ "$only" = iPad ] || try iPhone "keys"
exit $((failed + crashed > 0))
