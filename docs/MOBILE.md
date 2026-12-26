# Riffline on phones and tablets

The game client in [`godot/`](../godot) is one Godot 4.8 project for Windows,
macOS, Linux, iPhone/iPad and Android (and Steam). Song analysis stays in the
Python engine, which runs on computers.

## What works where

| | Windows / macOS / Linux | iPhone / iPad | Android |
|---|---|---|---|
| Play songs, all five instruments, kit view, practice | yes | yes | yes |
| Touch: tap the kit's drums on screen | yes | yes | yes |
| Guitar / bass via USB audio interface (or mic) | yes | yes (class-compliant interfaces) | yes (USB audio, higher latency) |
| MIDI keyboard / e-kit / Launchpad over USB | yes (built into Godot) | yes, with the `RifflineMidi` plugin (CoreMIDI) | yes, with the `RifflineMidi` plugin (android.media.midi) |
| Import any audio file | yes, if the engine is installed (`pip install riffline`) | no, add song folders made on a computer | no, add song folders made on a computer |
| Add a song folder | folder picker | Files app → Riffline | folder picker |
| Songs over Wi-Fi | sends ("Send to a phone"), and gets | gets (finds the computer* or type its address) | gets (finds the computer or type its address) |

\* Finding computers by broadcast needs Apple's multicast networking entitlement, which has
to be requested from Apple. An iPhone or iPad asks every address of its own network one by one
instead (`song_share.gd`). Neither way sees a computer behind another router (one on the main router's cable, the
iPad on a Wi-Fi router's own network): type the address shown on the computer, which does reach it.
The preset adds the local-network prompt (`NSLocalNetworkUsageDescription`); Android's adds
the internet and network-state permissions. On the computer, Windows or macOS asks once to
let Riffline accept connections on the local network.

## Screen sizes
The game is laid out on a 1280 x 760 canvas stretched to the window. On phones that would make
text about half the usual size, so `godot/scripts/device_scale.gd` enlarges everything until one
unit is 0.75 dp, but never past a 900 x 520 canvas: every screen has to fit that. Screens shorter
than 640 units (`UI.compact()`) fold things away: two columns on the title screen, one "Add songs…"
button, smaller margins. Screens stay inside the system's safe area (camera notch, rounded corners)
while the stage behind them fills the display.

To see every screen as a phone shows it, on a computer:

```
godot --path godot -- --screenshots=shots --view=1126x520 --notch=36
```

## USB MIDI on phones: the RifflineMidi plugin

Godot has no MIDI input on iOS or Android, so Riffline brings its own, in
[`plugins/`](../plugins). Both halves present the same engine singleton,
`RifflineMidi`, which `godot/scripts/input_hub.gd` uses when Godot's own MIDI
isn't available:

```
signal note_on(midi: int, velocity: int, channel: int, device: String)   # 1..127, 1..16
signal note_off(midi: int, channel: int, device: String)
signal devices_changed                     # plugged in or out
func get_devices() -> PackedStringArray
func send_to(match: String, data: PackedByteArray) -> bool   # Launchpad lights
func get_output_delay() -> float           # iOS only: seconds from the game to the ears...
func get_input_delay() -> float            # ...and from the microphone to the game (sound_delay.gd)
```

`channel` and `device` let band mode give each player their own instrument. Only
Android's half sends them so far; without them (iOS) band mode offers "Any MIDI
instrument" alone.

`send_to` sends whole MIDI messages (SysEx included) to the first device whose
name contains one of the `|`-separated words in `match`. `led_out.gd` uses it
on phones for the Launchpad's lights; on computers it goes through the
analyser's MIDI bridge instead, because Godot itself can't send MIDI.

* **Android** (`plugins/android`, Kotlin): a Godot Android plugin (v2) using
  `android.media.midi`. It opens every MIDI device as it appears, connects all
  of its output ports (and its first input port, for sending), and parses the byte stream (running status, real-time
  bytes, SysEx, split reads: see `MidiParser.kt` and its unit tests).
  Build: `cd plugins/android && gradle installToGodot` (JDK 17 + Android SDK),
  which drops `riffline-midi-{debug,release}.aar` into
  `godot/addons/riffline_midi/android/`.
* **iPhone / iPad** (`plugins/apple`, C++ GDExtension): CoreMIDI with the
  MIDI 1.0 Universal MIDI Packet API, connected to every source and
  reconnected when devices change (`ump.h` is the parser, with tests). Build on
  a Mac with Xcode: `pip install scons && bash plugins/apple/build.sh`. It
  installs the iOS libraries (and a macOS build, so the Mac editor loads it
  cleanly) into `godot/addons/riffline_midi/apple/`. It isn't kept in the repo
  for Windows/Linux, where Godot would report the missing libraries.
* **The editor plugin** `godot/addons/riffline_midi` (enabled in the project)
  adds the Android library to Android exports and links CoreMIDI into iOS
  exports. Without the built plugins, exports still work, just without phone MIDI.
* **CI** (`.github/workflows/plugins.yml`) builds the Android plugin
  when the plugins change on `main`, runs its unit tests and attaches it to the
  run. The iOS/macOS plugin is built only by hand (Actions > Phone MIDI plugins >
  Run workflow, with its box ticked): macOS minutes cost a private repository ten
  times as much. Its parser tests run on every pull request (`ci.yml`).

## An Android build to try

`.github/workflows/android.yml` builds the app with its MIDI plugin on GitHub (Actions > Android app > Run workflow)
and attaches it to the run for a few days as `Riffline-test.apk`: 64-bit phones, Android 7 or later. To try it, copy it
to the phone, open it there and allow installing from that app. It's signed with a key made for that one build, so
Android won't put a newer build over it: uninstall the old one first, which also removes the songs in it.

Then the same run tries it in a simulated phone with Android 14 (`scripts/try_android.sh`): opened as a player opens
it; its own check (`--self-check`) of sound, the demo song and the microphone, saying yes when Android asks; notes from
a make-believe MIDI keyboard and lights on a make-believe Launchpad (`plugins/android/fake-piano`, a separate little
app that is never part of the game), through the real plugin; the test bot on keys, drums, pads, guitar and vocals
(with nothing drawn, since a phone without a graphics chip is slow; where it still gets under 20 pictures a second, only
that the game understands what's played is checked, not how well it's timed); and a picture of every screen,
attached to the run. What it can't tell: how fast a real phone draws, how late its sound
is, and how it gets on with a real instrument on its USB port.

To build it on your own computer: `gradle installToGodot` in `plugins/android`, then in Godot Project > Install
Android Build Template, and export the preset "Android test". The preset "Android" makes the bundle (AAB) that Google
Play wants, which needs a key of your own.

## An iPad or iPhone build to try

`.github/workflows/ios.yml` (Actions > iOS app > Run workflow) builds the app with its MIDI plugin on one of GitHub's
Macs, tries it in a simulated iPad and iPhone (`scripts/try_ios.sh`: its own check, a make-believe MIDI keyboard and
Launchpad, the test bot, every screen) and attaches the Xcode project to the run for a few days as `Riffline-xcode`.

To put it on a real one you need a Mac with Xcode and an Apple account; a free one will do, but then the app stops
opening after 7 days. Open `Riffline.xcodeproj`, choose your team under Signing & Capabilities, connect the iPad or
iPhone, choose it at the top and press Run. The first time, the device wants Developer Mode switched on (Settings >
Privacy & Security) and the developer trusted (Settings > General > VPN & Device Management).

To make the project on your own Mac: `bash plugins/apple/build.sh`, then export the preset "iOS test" from Godot. It
has an app id of its own (`org.riffline.game.test`), so it can stand beside the real one.

## How the MIDI plugin is tested

Status: the game's side is tested against a stand-in plugin with the same
signals and methods (`godot/tests/fake_midi.gd`), including the Launchpad's
lights going out through `send_to`. The Android plugin also runs in the simulated phone, with make-believe
devices (see above). Neither has met a real instrument yet, so the first real test is the GO:KEYS, Nitro Max or
Launchpad on a phone.

A trap the simulated phone found: on Android `has_method()` only knows Godot's own methods, not those of a plugin, so
the game never listed the connected devices (`input_hub.offers` asks properly).

GO:KEYS, the Nitro Max and Launchpads plug in with a USB-C or Lightning to USB
adapter (USB-C iPads and phones take a USB-C cable directly). Bluetooth MIDI
devices appear too once paired in the system settings.

## Still to do for the stores

1. **Try the MIDI plugin on real phones** (see above).
2. **Getting songs onto the phone.** Today: over Wi-Fi from the desktop game (Songs →
   "Send to a phone"; on the phone, "Get songs from a computer" and the six-digit code), or
   copy folders made by `riffline analyze` (Files app on iOS, folder picker on Android).
   Next: read them from a cloud folder.
   Later: an on-device analyser (native DSP plus small ONNX / Core ML models).
   Players' music is never uploaded to a server.
3. **Latency on Android.** Godot's audio input is fine for scoring but adds
   latency on many Android phones; an Oboe-based input plugin would tighten it.
4. **Builds and accounts.**
   * Android: Android SDK + JDK 17, Godot export templates, a Google Play
     developer account ($25 once). `export_presets.cfg` has a starting preset
     (AAB, microphone permission).
   * iOS: a Mac with Xcode, an Apple Developer account ($99/yr). The preset
     enables Files-app access to the song folder and the microphone prompt.
5. **Store listing.** The app ships only its own demo song and plays files the
   player adds, like other apps that play the user's own music.

## Running the Godot project

* Open `godot/project.godot` in Godot 4.8 and press Play.
* Tests: `godot --headless --path godot --script res://tests/run_tests.gd`
* Screenshots of every screen: `godot --path godot -- --screenshots=<folder>`
