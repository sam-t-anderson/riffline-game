# Roadmap

## 0.1: foundations (now)
- [x] Engine: decode any ffmpeg-supported format (DSD included), beats, bars,
      reference pitch, key, chords, bass line, drums, tuning inference, fret
      assignment, difficulty levels, sections; chart + audio output
- [x] Engine: optional Demucs separation and basic-pitch transcription hooks;
      bring-your-own stems (`--stem`)
- [x] Game: native window (pygame-ce), song library, drag-and-drop / dialog import
      with background analysis
- [x] Game: perspective highway for guitar, bass, keys, drums and pads;
      Names / Diagram views (neck, keyboard, kit, 8x8 pad grid)
- [x] Input: MIDI with hot-plug and MIDI learn (GO:KEYS, Nitro Max, Launchpad,
      MIDI guitar); audio interface with attack + pitch + chord verification;
      tuner; computer keyboard
- [x] Practice: speed 25–150 % (pitch kept), mute your part, section loops,
      wait mode, speed trainer, "Learn this song", tutorials for every instrument

## 0.2: accuracy and feel
- [x] Demucs + basic-pitch tested end to end on three real songs (rock, pop,
      electronic) against published chords and tabs; chords now use the bass
      note and the key, guitar tuning is chosen by how playable the shapes are,
      the relative key is settled by where phrases start, beat-grid slips onto
      the off-beat are corrected from the kick drum, and drum hits are placed on
      their attack (on the demo song: about 2 ms off instead of up to 30 ms)
- [x] Tuning alternatives: play a part in your current tuning instead of the
      recording's (Godot client)
- [x] Godot: first-run welcome (instrument, live connection test, first song),
      drag-and-drop import queue with progress, song search, one-time how-to cards
- [ ] GPU detection; offer the models as an in-game download so the base
      install stays small
- [ ] Snare vs. open hi-hat on off-beats (dance music), toms and ride
- [ ] Drum transcription model: toms, ride, and hi-hats under snares are weak
      with band-splitting; bass-note attacks leak into kick detection without
      separation
- [ ] Latency calibration screen (play along to clicks, measure offset)
- [ ] Faster speed changes (real-time time-stretch instead of pre-rendering)
- [ ] Structure detection (intro / verse / chorus) for section names
- [ ] Time signatures other than 4/4; tempo changes
- [ ] Guitar techniques: bends, slides, hammer-ons from pitch contours
- [ ] Left / right hand split for keys
- [ ] Store audio devices by name (indices change when devices are plugged in)

## 0.3: shipping
- [x] `riffline-engine`: the analyser as a standalone program (base and full
      builds), found by the Godot game beside its executable; CI builds it for
      Windows, macOS and Linux. Tested end to end on Windows
- [ ] Run `package_game.py` with export templates; sign and notarize on macOS
- [ ] Offer the full analyser (Demucs + basic-pitch) as an optional download
- [ ] Bundle ffmpeg; first-run checks for audio/MIDI permissions (macOS)
- [ ] Steamworks: achievements, cloud saves for settings and scores
- [ ] Chart editor: fix notes, move sections, change tuning
- [ ] Controller-friendly menus, fullscreen and display options, UI scale

## Phones and tablets (Godot client, in progress)
The Python game can't ship to the App Store or Google Play, so the game client is
being ported to Godot (MIT): one project for Windows, macOS, Linux, iOS, Android
and Steam. See MOBILE.md.
- [x] Godot project: chart loading, targets, keyboard fitting, judging, pitch
      detection (59 headless tests mirroring the Python ones)
- [x] Playback with pitch-kept speed, audio-clock timing, pre-roll, stems and
      "your part" volume; desktop MIDI, computer keyboard, audio-interface input
- [x] Highways: your-kit drum view, lanes, keys on any keyboard size, guitar and
      bass names/diagram, pad grid; HUD, pause/practice menu, results
- [x] Song list, settings (keyboard size, drum style, MIDI learn, inputs),
      desktop import through the engine, song folders on phones; touch drums
- [x] Export presets for Windows, macOS, Linux, Android, iOS
- [x] Tutorials and "Learn this song" ported (same lessons as the Python game,
      checked by tests on both sides), with a tuner for tuning steps, progress
      ticks, and "Next lesson" after each one
- [x] `RifflineMidi` native plugins written: Android (Kotlin, android.media.midi),
      iOS (C++ GDExtension, CoreMIDI); export hooks; CI builds; contract tests
- [ ] Run the MIDI plugins on real phones with the GO:KEYS / Nitro Max
- [ ] Touch keys for the keyboard view; Launchpad pad lights
- [ ] First Android and iOS builds on real devices
- [ ] Phones import songs analysed on a computer (Wi-Fi transfer or a cloud
      folder) in the first version; an on-device analyser (native DSP + small
      ONNX/Core ML models) later. No server-side analysis of players' music
- [ ] USB MIDI on iOS (CoreMIDI) and Android (android.media.midi); USB audio
      interfaces for guitar/bass; low-latency audio on Android via Oboe
- [ ] Tablet-first layouts; Apple ($99/yr) and Google Play ($25) developer accounts

## Later
- [ ] Kit layout editor (other e-kits and acoustic setups, left-handed kits)
- [ ] More instruments: 5/7-string guitar, 5-string bass, ukulele, vocals
- [ ] Launchpad melodic (Keys) layout; LED feedback in Programmer mode
- [ ] MusicXML / Guitar Pro / MIDI export of charts
- [ ] Two players on one machine
- [ ] GPU renderer (moderngl, or a move to Godot) if visuals need it
