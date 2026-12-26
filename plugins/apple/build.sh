#!/usr/bin/env bash
# Build the RifflineMidi GDExtension for iPhone/iPad (device + simulator) and
# macOS, then install it into the Godot project. Run on a Mac with Xcode:
#
#   pip install scons
#   plugins/apple/build.sh
#
# GODOT_CPP_REF picks the godot-cpp release (extensions load in newer Godot 4.x).
set -euo pipefail
cd "$(dirname "$0")"

GODOT_CPP_REF="${GODOT_CPP_REF:-godot-4.5-stable}"
JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"
OUT="../../godot/addons/riffline_midi/apple"

if [ ! -d godot-cpp ]; then
  git clone --depth 1 --branch "$GODOT_CPP_REF" https://github.com/godotengine/godot-cpp.git
fi

# Only the few of Godot's classes the plugin uses: all of them took over an hour on GitHub's Macs.
scons() { command scons -j"$JOBS" build_profile=build_profile.json "$@"; }
for target in template_debug template_release; do
  scons platform=ios target="$target" arch=arm64
  scons platform=ios target="$target" ios_simulator=yes arch=universal
  scons platform=macos target="$target" arch=universal
done

mkdir -p "$OUT"
for target in template_debug template_release; do
  plugin="libriffline_midi.ios.$target"
  rm -rf "$OUT/$plugin.xcframework" "$OUT/libgodot-cpp.ios.$target.xcframework"
  xcodebuild -create-xcframework \
    -library "bin/$plugin.a" \
    -library "bin/$plugin.simulator.a" \
    -output "$OUT/$plugin.xcframework"

  device_cpp="$(ls godot-cpp/bin/libgodot-cpp.ios."$target"*.a | grep -v simulator | head -1)"
  simulator_cpp="$(ls godot-cpp/bin/libgodot-cpp.ios."$target"*simulator*.a | head -1)"
  xcodebuild -create-xcframework \
    -library "$device_cpp" \
    -library "$simulator_cpp" \
    -output "$OUT/libgodot-cpp.ios.$target.xcframework"

  rm -rf "$OUT/libriffline_midi.macos.$target.framework"
  cp -R "bin/libriffline_midi.macos.$target.framework" "$OUT/"
done
cp riffline_midi.gdextension "$OUT/"
echo "Installed RifflineMidi into $OUT"
