#!/bin/bash
# Try the finished Linux game as somebody who just downloaded it, on whatever Linux this is:
#
#     docker run --rm -v "$PWD:/here:ro" archlinux bash /here/scripts/try_linux.sh /here/Riffline-0.1.6-linux-x64.tar.gz /here/song.m4a
#
# It's unpacked into a folder with an awkward name and checks itself (godot/scripts/self_check.gd): its sounds, fonts
# and licences, then the song imported, played and saved as an MP3. No display or sound card is needed.
set -eu
packed="$1"; song="${2:-}"
grep PRETTY_NAME /etc/os-release || true
ldd --version 2>&1 | head -1
here="$(mktemp -d)/José Пользователь 夜"
mkdir -p "$here/home"
tar -xzf "$packed" -C "$here"
export HOME="$here/home" XDG_DATA_HOME="$here/home/data" XDG_CACHE_HOME="$here/home/cache" XDG_CONFIG_HOME="$here/home/config"
cd "$here"
status=0
timeout 900 ./Riffline/Riffline.x86_64 --headless --audio-driver Dummy -- "--self-check=$here/report.json" ${song:+"--self-check-song=$song"} > said.txt 2>&1 || status=$?
grep -E "^(ok  |FAIL)" said.txt || true
if [ "$status" != 0 ]; then
  echo "exit code $status"; tail -40 said.txt
fi
exit "$status"
