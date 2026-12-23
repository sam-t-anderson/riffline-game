#!/bin/bash
# Tries the Android app on a simulated phone (.github/workflows/android.yml), one whose adb may be root:
#   bash scripts/try_android.sh Riffline-test.apk fake-piano.apk <folder for pictures and logs>
# It opens as a player opens it, checks itself, hears a (make-believe) MIDI keyboard, is played by the test bot and
# shows every screen.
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

adb root > /dev/null; adb wait-for-device; adb install -r "$apk" && adb install -r "$piano" || exit 1
echo "Android $(adb shell getprop ro.build.version.release), $(adb shell wm size), $(adb shell wm density), MIDI: $(adb shell pm list features | grep -c software.midi)"

adb logcat -c; adb shell monkey -p $app -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1; sleep 25  # as a player starts it, allowed nothing yet
adb exec-out screencap -p > "$out/opens.png"; echo "== opens"; report opens
adb shell pidof $app > /dev/null || { echo "FAIL opens: it closed"; failed=1; }
adb shell pm grant $app android.permission.RECORD_AUDIO

run checks-itself 90 --self-check=user://check.json --self-check-midi
report checks-itself 40
adb exec-out cat $files/check.json > "$out/check.json"; grep -q '"ok": true,$' "$out/check.json" && ! grep -q '"ok": false' "$out/check.json" || { echo "FAIL checks-itself"; failed=1; }

for part in keys drums pads guitar vocals; do
  run play-$part 150 --playtest=$part --playtest-skill=good --playtest-fail=normal --playtest-out=user://play.json
  adb exec-out cat $files/play.json > "$out/play-$part.json"; adb shell rm -f $files/play.json
  python3 scripts/check_playtest.py "$out/play-$part.json" $part good || { failed=1; report play-$part; }
done

run screens 240 --screenshots=user://shots
report screens 8
adb pull $files/shots "$out/screens" > /dev/null; echo "$(ls "$out/screens" | wc -l) screens"; [ "$(ls "$out/screens" | wc -l)" -ge 30 ] || { echo "FAIL screens"; failed=1; }
adb shell dumpsys package $app | grep -E "versionName|codePath|dataDir" | head -3; adb shell du -sh /data/app/*/$app* /data/data/$app 2> /dev/null
exit $failed
