#!/bin/bash
# Tries the Android app on a simulated phone (.github/workflows/android.yml), one whose adb may be root:
#   bash scripts/try_android.sh Riffline-test.apk fake-piano.apk <folder for pictures and logs>
# It opens as a player opens it, checks itself, hears a make-believe MIDI keyboard, lights up a make-believe Launchpad,
# asks for the microphone, is played by the test bot and shows every screen. A simulated phone draws without a graphics
# chip, a few pictures a second: too few to play by, so the bot plays with nothing drawn, and where that's still too slow
# it only has to be understood (check_playtest.py --slow). The pictures come last.
apk="$1"; piano="$2"; out="$3"; app=org.riffline.game; files=/data/data/$app/files; mkdir -p "$out"; failed=0

report() {  # name: what the game said, and whether it crashed
  adb logcat -d > "$out/$1-log.txt"
  grep -E " godot|FATAL|AndroidRuntime|F DEBUG|FakePiano" "$out/$1-log.txt" | sed -E 's/^[0-9-]+ [0-9:.]+ +[0-9]+ +[0-9]+ //' | cut -c1-200 | tail -"${2:-25}"
  if grep -q -E "FATAL EXCEPTION|F DEBUG|SCRIPT ERROR" "$out/$1-log.txt"; then echo "FAIL $1: it crashed, or a script error"; failed=1; fi
}

run() {  # name, seconds at most, then the game's switches: it closes itself when it's done
  local name="$1" most="$2" i=0; shift 2
  adb shell am force-stop $app; adb logcat -c
  adb shell am start -W -n $app/com.godot.game.GodotApp --esa command_line_params "$(IFS=,; echo "--,$*")" > "$out/$name-start.txt" 2>&1
  while adb shell pidof $app > /dev/null; do
    sleep 2; i=$((i + 2)); [ $i -ge "$most" ] && { echo "FAIL $name: still going after $i s"; failed=1; adb exec-out screencap -p > "$out/$name.png"; break; }
  done
  echo "== $name: $i s"
}

yes_you_may() {  # presses the phone's own button when it asks the player for something
  for _ in $(seq 1 25); do
    adb shell uiautomator dump /data/local/tmp/ui.xml > /dev/null 2>&1
    at=$(adb shell cat /data/local/tmp/ui.xml 2> /dev/null | tr '>' '\n' | grep permission_allow_foreground_only_button | grep -o 'bounds="[^"]*"' | grep -o '[0-9]*' | tr '\n' ' ')
    if [ -n "$at" ]; then
      adb exec-out screencap -p > "$out/asks.png"; set -- $at
      adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2)); echo "the phone asked, and was told yes"; return
    fi
    sleep 1
  done
  echo "the phone never asked"
}

adb root > /dev/null; adb wait-for-device; adb install -r "$apk" && adb install -r "$piano" || exit 1
echo "Android $(adb shell getprop ro.build.version.release), $(adb shell wm size), $(adb shell wm density), MIDI: $(adb shell pm list features | grep -c software.midi)"

adb shell settings put secure immersive_mode_confirmations confirmed  # (Android's own word about full screen)
adb logcat -c; adb shell monkey -p $app -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1; sleep 25  # as a player starts it, allowed nothing yet
adb exec-out screencap -p > "$out/opens.png"; echo "== opens"; report opens
adb shell pidof $app > /dev/null || { echo "FAIL opens: it closed"; failed=1; }

yes_you_may > "$out/asked.txt" & run checks-itself 150 --self-check=user://check.json --self-check-midi; wait
cat "$out/asked.txt"; grep -q "told yes" "$out/asked.txt" || { echo "FAIL: nobody could say yes to the microphone"; failed=1; }
report checks-itself 40
grep -q "FakePads: lights: f0 00 20 29 02 0d 0e 01 f7" "$out/checks-itself-log.txt" || { echo "FAIL: the Launchpad got no lights"; failed=1; }
adb uninstall org.riffline.fakepiano > /dev/null  # it would play along with the bot
adb exec-out cat $files/check.json > "$out/check.json"; grep -q '"ok": true,$' "$out/check.json" && ! grep -q '"ok": false' "$out/check.json" || { echo "FAIL checks-itself"; failed=1; }

for part in keys drums pads guitar vocals; do
  run play-$part 150 --playtest=$part --playtest-skill=good --playtest-fail=normal --playtest-undrawn --playtest-out=user://play.json
  adb exec-out cat $files/play.json > "$out/play-$part.json"; adb shell rm -f $files/play.json
  python3 scripts/check_playtest.py "$out/play-$part.json" $part good --slow || { failed=1; report play-$part; }
done

run screens 240 --screenshots=user://shots
report screens 8
adb pull $files/shots "$out/screens" > /dev/null; echo "$(ls "$out/screens" | wc -l) screens"; [ "$(ls "$out/screens" | wc -l)" -ge 30 ] || { echo "FAIL screens"; failed=1; }
adb shell dumpsys package $app | grep -E "versionName|codePath|dataDir" | head -3; adb shell du -sh /data/app/*/$app* /data/data/$app 2> /dev/null
exit $failed
