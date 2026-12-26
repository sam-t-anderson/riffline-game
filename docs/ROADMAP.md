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
- [x] The analyser as an in-game download, and a build for NVIDIA graphics cards offered where there's one
      (`scripts/package_engine.py`, `engine_download.gd`); needs a public place to download from
- [x] A public release to download the analyser from; NVIDIA's libraries fetched from pypi.org once the player accepts its terms
- [x] Measurement tool (`riffline evaluate`) over eight openly licensed datasets;
      results in docs/EVALUATION.md
- [x] Neural beats (Beat This!), chords (lv-chordia) and piano (Transkun); pyin
      for bass; our own drum model trained on Groove MIDI + StemGMD (snare +19 to
      +27 points, toms from 0 to 30-69)
- [x] Unsure sections marked; chart editor in the Godot client
- [x] Pad kits cut from the song's stems; Launchpad lights and effects;
      song backgrounds and shareable song packs
- [x] Test-play bot: plays every instrument through the real input paths at five
      skill levels; it found and fixed bass/guitar attack, pitch and chord
      judging, chord timing, and a screen-change bug that paused the next song
- [x] Optional fail meter (Forgiving / Normal / Strict)
- [x] Input delay per instrument, and Tune: play along to a click, every key,
      string, drum or pad at least five times; per-input corrections
- [x] Quality of life (Godot): personal bests, timing chart and section scores on the
      results screen, early/late labels, note speed, resume countdown, quick restart,
      song previews, sorting and favourites, volume per sound, colour-blind colours,
      left-handed layouts, auto-pause when a MIDI instrument is unplugged
- [x] Vocals: the sung melody from the vocals stem, the player's lyrics lined up
      with it (.lrc, .txt, tags or pasted; optional transcription with faster-whisper),
      a pitch track with word-by-word lyrics, pitch judging by difficulty, singing
      lessons, Tune for the microphone, the test bot sings
- [x] Rap: spoken phrases become syllables to say in time, at any pitch (found by how the pitch
      glides; tuned on synthesized speech, not yet tried on real rap recordings); bot mode `vocals-rap`;
      the chart editor turns sung notes into rap and back, one at a time or a section at once
- [x] Vocals: a second voice found in the song (and the tune followed under it), harmonies made up from the
      key and chords, a guide tone, two singers in band mode, vibrato and slides drawn on the notes
- [x] Whole imports measured (docs/EVALUATION.md): no notes for parts nobody plays, tunes of real singers that
      keep their pitch, no rap where there's singing, the same song from the same file every time
- [x] Harmonies, three and four voices and rap by real people measured (Cantoría, JamendoLyrics; `measure_voices.py`)
- [x] Plain-text lyrics placed by the words the model hears, not spread evenly; on 29 real songs 90% of the words are
      within a second (27% before)
- [x] Rap told from singing by how fast the words come, too; the song's language found when its beginning isn't clear
- [x] Rap held on steady notes: the two hip-hop songs with none heard are rapped in tune, on the song's own notes, so a
      tune is what they get
- [x] Lyrics heard in the vocals (faster-whisper "small", bundled in the full analyser)
- [x] More lessons: strumming, roots and fifths, reading rhythms (keys, drums, pads),
      a first drum fill
- [x] Practice history, day streak and weekly minutes
- [x] The test-play bot runs in CI for every instrument (perfect, mostly good, mostly
      misses), headless on the silent audio driver
- [x] Gamepad menus (Steam Deck), menu/text size, full screen, V-sync
- [x] Band mode: 2-4 players side by side, inputs routed by MIDI device or channel,
      audio input 1/2, or the computer keyboard; pads with the song's pad kit and lights
- [x] The demo song has a pad kit; band mode is test-played in CI
- [x] A Windows build with the full analyser beside the game (scripts/package_game.py);
      the analyser imports real songs with no Python, offline
- [x] Chords and bars of a guitar alone, measured on all of GuitarSet: good when it strums or picks chords (major/minor
      82-91 %, bar starts 94 %), weakest on jazz and funk voicings (70 %); a lone melody line can't be told
- [x] Hi-hats in dense mixes: the drum model's hi-hat threshold 0.4, BabySlakh hi-hat F1 37.6 -> 62.3
- [x] Rides told from hi-hats; both measured in real mixes (STAR Drums, Tiny AAM)
- [x] Guitar and keys in full mixes: notes that leaked in or only ring on are left out, and the keys have two listeners
      (Tiny AAM guitar 43 -> 50, keys 30 -> 38; BabySlakh guitar 23 -> 24, keys 38 -> 41)
- [x] The drum detector trained again, on drums separated from made-up songs: better at every piece over the 44 test
      songs (cymbals 32 -> 46, rides 27 -> 47, toms 52 -> 64, snare 82 -> 86, hi-hats 69 -> 73)
- [ ] Crashes in dense mixes: a little better with that (F1 25 -> 29), and still the weakest; most are taken for
      another cymbal or not heard
- [x] Low notes leaking into kick detection without separation: a weak low attack whose sound
      doesn't drop into a kick's thud is a note (on the demo: 48 kicks found for 32, now 32 for 32)
- [x] Faster speed changes: the Godot game changes speed live (pitch-kept); the Python prototype
      still pre-renders
- [x] Structure detection: Intro / Verse / Pre-chorus / Chorus / Bridge / Outro from repeated
      four-bar blocks (harmony, loudness, tone colour); synthetic-song tests
- [x] Time signatures: 3/4 from where the accents repeat (any meter from Beat This!'s bars);
      tempo changes followed by the built-in beat tracker; time signatures in MIDI export
- [x] Techniques from the pitch line and the attacks: hammer-ons, pull-offs, slides (legato notes,
      judged by pitch without a pick attack) and bends; marked on the highway; bot mode `bass-legato`
- [x] Left / right hand split for keys (hands follow the music; practise one hand)
- [x] Store audio devices by name (the Godot game does; the Python prototype still uses indices)

## 0.3: shipping
- [x] `riffline-engine`: the analyser as a standalone program (base and full
      builds), found by the Godot game beside its executable; CI builds it for
      Windows, macOS and Linux. Tested end to end on all three
- [x] Windows build: game, analyser and ffmpeg in one folder or zip; the finished game checks itself
- [x] A trained model that breaks no longer stops an import: that part is done the built-in way
- [x] Linux build, Steam Deck included: made on GitHub's machines, tried there on Arch, Debian, Ubuntu and Fedora.
      Still to try: a real Steam Deck, and MIDI and an audio interface on a real Linux computer
- [x] Mac build (Apple processors, macOS 14 or later): made and tried on GitHub's machines when asked. Not signed with an
      Apple account, so macOS has to be told to open it
- [ ] Sign and notarize on macOS; sign on Windows
- [x] Offer the full analyser (Demucs + basic-pitch) as an optional download (see above)
- [x] Bundle ffmpeg
- [ ] First-run checks for audio/MIDI permissions (macOS)
- [x] Achievements (21), shown in the game and set on Steam when GodotSteam is present
- [x] Visual design: a stage look throughout (Barlow type, slanted glowing buttons, an animated
      backdrop with spotlight beams, lit highways and glossy notes, a new title screen, grades on
      the results screen, screen transitions, "Reduce motion")
- [x] Drum notes as flat, matte circles that fill a ring on their drum, in all three drum views; faster
      drawing (the highway only looks at nearby notes, however long the song)
- [x] A stage that plays along: the lights rise with the multiplier and swell on the beat; callouts
      for multipliers, streaks and full combos; a title card with the count-in; a rolling score
- [ ] Steamworks: cloud saves for settings and scores; the GodotSteam add-on in release builds
- [x] Chart editor: fix notes and chords, snap, undo, restore; unsure sections marked
- [x] Controller-friendly menus, fullscreen and display options, UI scale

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
- [x] Fan drum view (default): one wedge-shaped lane per piece, no lane crosses
      another piece; smooth hit effects and a single judgement word per hit;
      optional note names on every key
- [x] Tutorials and "Learn this song" ported (same lessons as the Python game,
      checked by tests on both sides), with a tuner for tuning steps, progress
      ticks, and "Next lesson" after each one
- [x] `RifflineMidi` native plugins written: Android (Kotlin, android.media.midi),
      iOS (C++ GDExtension, CoreMIDI); export hooks; CI builds; contract tests
- [ ] Run the MIDI plugins on real phones with the GO:KEYS / Nitro Max
- [x] Launchpad lights on phones: the MIDI plugins can send (`send_to`)
- [x] Touch keys for the keyboard view (multi-touch chords; tested by the bot in CI)
- [x] The Android app built on GitHub and tried in a simulated phone: opened, played by the bot, microphone, a
      make-believe MIDI keyboard and Launchpad through the real plugin, every screen (`.github/workflows/android.yml`)
- [x] A first iOS build, on a real iPad (Air 4) and iPhone (17 Pro Max): the bot plays all five instruments, touch,
      microphone, sound delay, every screen, songs from a computer. GitHub builds it and tries it in simulated ones
      (`.github/workflows/ios.yml`)
- [ ] On that iPhone the picture sometimes stays at 60 a second after running at 120: cause not found
- [ ] The Android app on a real phone
- [x] Songs from a computer to a phone over Wi-Fi ("Send to a phone" / "Get songs from a computer":
      found by broadcast or typed address, six-digit code)
- [x] Removed songs kept 30 days in "Recently removed", Undo after removing a song or a setlist
- [x] A song pauses when the game goes behind another window; the window's place and the last song are kept
- [x] Show in the song list (a part for me, not played yet, easy for me, a challenge, added this week) and
      "Surprise me"
- [x] Songs to a folder and back: many at once, to a cloud folder or a USB stick, and in on another computer
- [ ] Phones import songs analysed on a computer (a cloud
      folder) in the first version; an on-device analyser (native DSP + small
      ONNX/Core ML models) later. No server-side analysis of players' music
- [ ] USB audio interfaces for guitar/bass on phones; low-latency audio on Android via Oboe
- [x] Flat, matte notes on every instrument, matching the drums' circles
- [x] Setlists: songs in a row, each starting by itself, with results for the whole set
- [x] Even volume between songs (integrated loudness, ITU-R BS.1770-4; `riffline loudness` adds it to
      songs analysed earlier, and the game runs that by itself)
- [x] Band mode in the new look: title card, count-in, a graded card per player
- [x] An audible count-in at the song's tempo, landing on its first bar, and a metronome
- [x] Bar by bar: how each bar went, the hardest few picked out, and looping any bars (results and
      pause menu)
- [x] Album covers from the imported file or the folder beside it, or chosen; left out of shared packs
      without audio
- [x] Capo for guitar chords: the best fret suggested, open shapes shown, the sounding notes judged
- [x] Difficulty ratings per song, instrument and level, and sorting by them
- [x] Progress screen: practice calendar, weekly accuracy, songs close to the next grade
- [x] Backup file: scores, history, achievements, setlists and settings, merged when brought in
- [x] Today's practice: a lesson, the bars that went wrong last time, a song within reach
- [x] Hands-free choices after a song, from the drums, keyboard, pads or strings
- [x] Sounds for menus, results and achievements, made by the game
- [x] Song index: lists read a small summary of each song, so big libraries open at once
- [x] Listen back: a run heard and seen again, from MIDI notes or the microphone
- [x] Other languages: every text translatable, files anyone can add, a stretched tryout language that
      finds what was missed or no longer fits
- [x] French, German and Brazilian Portuguese as first drafts, fitted on every screen at every size
- [x] Fonts for menus in other alphabets: Noto Sans for Greek, Cyrillic, Arabic, Hebrew, Devanagari, Thai, Japanese,
      Korean and Chinese, used for a menu language written in them, as heavy and as narrow as the Barlow they stand in
      for (and leant in headings)
- [x] Russian and Japanese as first drafts: the first menus in other alphabets, fitted on every screen
- [ ] The drafts gone through by people who speak them
- [x] Screen readers: every control named, the drawn pictures described, messages read out, scrolling that
      follows the keys; checked on every screen in every language and through Windows UI Automation
- [x] "Reduce motion" and a new "High contrast" follow Windows' own settings until the player chooses
- [x] Without a mouse: something chosen on every screen, Tab and the D-pad reach every control (checked on every
      screen), Esc goes back, keys for the kit layout and the bar strip, a visible choice for lists and sliders
- [x] Listen, then play: two bars played to you, then your turn, moving on when they're right; the play screen
      tells a screen reader what it shows (turns, sections, the result)
- [x] Note cues: a sound just before each note (each drum its own, from where it sits; the note itself; the first
      of each sung line), a quarter beat to a beat early, in step at any speed
- [ ] Screen readers and note cues tried by somebody who plays without watching the screen
- [x] Saving a performance: sound alone or with the song behind it (WAV, MP3), or MIDI
- [x] Keyboards' sustain pedal, in Listen back and saved files (not on phones: the plugin passes notes only)
- [x] Levels hands can play: chords struck together, room between notes at any speed, only as many at once
      as there are fingers; chosen when a song is opened, so old imports have them too
- [x] Exact notes from a MIDI file or score (MusicXML), lined up with the recording; songs from such a file
      alone, played by a made-up band
- [x] Guitar Pro's own files read directly (.gp3, .gp4, .gp5, .gpx, .gp), with capo and natural harmonics
- [ ] Notes from files other people wrote, tried on their recordings; drums in Guitar Pro 6 files
- [x] Hear your part: the game plays guitar, bass, keys or drums along with the song, and the notes of a chart
      in the editor
- [x] Whole bars in the chart editor: copy, paste, empty, move by octaves, change one drum for another
- [x] A passage played in on your instrument becomes the chart, from MIDI or from the sound of a guitar or bass
- [x] A tune sung into the chart editor, or played on a keyboard
- [x] Real guitars heard: measured on open recordings and mostly made anew (98% of an acoustic solo's notes count
      where it was 78%, 87% on an electric where it was 33%; docs/EVALUATION.md); singing measured too
- [x] Home conditions: the song from loudspeakers beside the microphone (singers next to loudspeakers as loud as they are
      get 83% of the notes on Easy instead of 13%), quiet sound cards, distortion, hum and cheap microphones
- [x] No headphones needed anywhere: parts played in, Listen back and saved performances without the song from the
      loudspeakers; a microphone's delay found while playing, or by Tune with nobody playing
- [ ] The same in a real home: real bass guitars, amplifiers and rooms
- [x] Hundreds of songs and songs of 20 minutes: a quick start, a quick list and search, saving that doesn't hold
      anything up (`scripts/big_library.py`, `godot/tests/measure_speed.gd`)
- [x] Safe against crashes, power cuts, full disks and damaged files: nothing is written over, unsaved chart fixes and
      waiting imports survive, an unplugged microphone pauses the song
- [x] Any alphabet in titles, lyrics, file names and user folders; lyrics in old encodings, lines without spaces
      (Japanese, Chinese) or from right to left (Arabic, Hebrew); search and sorting without accents
- [x] Low tunings heard: open strings under E (Drop C and below) count on guitar
- [ ] Levels tried by players of each instrument, and tuned to what they say
- [x] Follow me: difficulty that goes up and down with how you play
- [x] Race your best: ahead or behind, live
- [x] Beat and bars in the chart editor: half and twice as fast, bar lines, meter, tapping along
- [x] Sounds for drums and keys played on the screen or the computer keyboard
- [x] Credits screen with every licence text; the analyser's are gathered when it's built
- [x] Lessons for the capo, hammer-ons and pull-offs, open hi-hats and rap
- [x] Open hi-hats drawn as rings; a song's title and artist can be changed
- [x] Guitar and bass attacks timed from where they begin, also over ringing notes
- [x] `godot/tests/check_flows.gd`: walks through the game with MIDI notes as a player would; runs in CI
- [x] `godot/tests/check_layout.gd`: opens every screen at four sizes and finds cut-off words, controls
      off the edge and spilling boxes; runs in CI
- [x] `scripts/check_all.py`: everything CI runs, on your own computer
- [x] Phone-size screens: bigger text and buttons from the screen's real size, menus that fold up on
      short screens, margins for the camera notch; checked at phone, tablet and desktop sizes with
      `--screenshots=DIR --view=1126x520 --notch=36` (not yet on a real phone)
- [ ] Apple ($99/yr) and Google Play ($25) developer accounts

## Later
- [x] Kit layout editor (presets for the Nitro Max, an acoustic 5-piece and a compact
      e-kit; left-handed kits through the mirror option)
- [x] More instruments: 7- and 8-string guitar, ukulele, 5- and 6-string bass (songs re-placed on
      the player's own instrument); vocals
- [x] Launchpad melodic layout: the keys part on the grid in fourths, with lights and sounds
- [x] Guitars and drum kits that are game controllers: shown to the game part by part, guitar and bass on five buttons
- [x] ...and in band mode, each player with their own
- [ ] The same tried with real ones (a Wii guitar on an adapter, a Stage Tour guitar and kit)
- [x] MIDI export of charts (tempo map, sections, chord names, optional lyrics)
- [x] MusicXML export (notation, tab for guitar and bass, grand staff for keys, drums, chord
      symbols, sections); Guitar Pro reads MusicXML
