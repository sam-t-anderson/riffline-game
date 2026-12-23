#!/bin/bash
# Tries the Android app on whatever phone adb sees (a simulated one in .github/workflows/android.yml):
#   bash scripts/try_android.sh Riffline-test.apk <folder for pictures and logs>
apk="$1"; out="$2"; app=org.riffline.game; mkdir -p "$out"; failed=0

run() {  # name, seconds to wait, the file it writes when it's done, then the game's switches
  local name="$1" wait="$2" done="$3"; shift 3
  adb logcat -c; adb shell am force-stop $app
  adb shell "run-as $app rm -f files/$done" 2> /dev/null
  adb shell am start -W -n $app/com.godot.game.GodotApp --esa command_line_params "$(IFS=,; echo "--,$*")" > "$out/$name-start.txt" 2>&1
  local i=0
  until adb shell "run-as $app ls files/$done" 2> /dev/null | grep -q "$done" || [ $i -ge "$wait" ]; do
    sleep 2; i=$((i + 2))
    adb shell pidof $app > /dev/null || break
  done
  sleep 1; adb exec-out screencap -p > "$out/$name.png"
  adb logcat -d > "$out/$name-log.txt"
  echo "== $name: after $i s, $(adb shell pidof $app > /dev/null && echo still open || echo closed)"
  grep -E "godot|FATAL|AndroidRuntime|DEBUG  *:" "$out/$name-log.txt" | grep -v "ProfileInstaller" | cut -c1-220 | tail -40
}

adb install -r -g "$apk" || exit 1
echo "$(adb shell getprop ro.build.version.release) on $(adb shell getprop ro.product.model), $(adb shell wm size), $(adb shell wm density)"
run opens 40 never.json
run checks-itself 120 check.json --self-check=user://check.json
adb exec-out run-as $app cat files/check.json
adb shell "run-as $app ls -laR files" | head -40
exit $failed
