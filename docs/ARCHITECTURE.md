# Riffline architecture

Riffline is a rhythm game played with **real instruments**. You import any audio
file you own; the analysis engine works out the key, tempo, tuning and the notes
each instrument plays, and writes a *chart*. The game scrolls that chart down a
note highway onto a picture of your instrument and scores what you actually play,
heard through an audio interface (guitar, bass) or read over MIDI (keyboard,
drums, pads).

There are two game clients sharing one engine and one chart format:
the **Godot client** (`godot/`, GDScript) for desktop, iPhone/iPad, Android and
Steam, and the original **Python client** (`src/riffline/game/`, pygame-ce),
the desktop prototype. Both implement the same targets, judging, highway
layouts and kit view (the Godot tests mirror the Python ones). See MOBILE.md.

On desktop the Godot client imports songs by running the engine as a child
process (`godot/scripts/importer.gd`): `riffline info --json` to find it, then
`riffline analyze FILE -o DIR` per file, one at a time on a background thread,
reading its `[ 58.0%] stage` lines for the progress card. Files dropped on the
window from any screen join the queue. `screens/welcome.gd` is the first-run
setup (instrument, live connection test, first song).

```
                         riffline (one Python package)
 ┌───────────────────────────── engine/ ────────────────────────────────────┐
 │ any audio file ─► decode (ffmpeg) ─► separate stems ─► transcribe notes  │
 │ mp3 flac aac alac        │           (Demucs, optional)  (basic-pitch,   │
 │ wav aiff dsd ogg …       ▼                │               optional;      │
 │                 tempo, beats, bars        ▼               pYIN fallback) │
 │                 reference pitch      key, chords, drums        ▼         │
 │                                                     tuning, frets, levels│
 │                          ─► song folder: chart.json + mix.ogg + stems/   │
 └──────────────────────────────────────────────────────────────────────────┘
              ▲ runs in a child process during import (UI stays live)
 ┌───────────────────────────── game/ ──────────────────────────────────────┐
 │ pygame-ce window ─ screens: menu, songs, import, play, results, settings, │
 │                    tutorials, tuner                                      │
 │ audio.py   PortAudio out: backing + "your part" mixer, pitch-preserving  │
 │            speed, DAC-timestamped clock.  PortAudio in: attack detection │
 │            in the callback, YIN pitch + chroma on demand                 │
 │ midi.py    python-rtmidi: hot-plug, timestamps, MIDI learn, pad lights   │
 │ targets/judge   what to hit, timing windows, streaks, wait mode          │
 │ render.py  perspective highway + neck / keyboard / kit / pad grid        │
 │ lessons.py tutorials and "Learn this song" walkthroughs                  │
 └──────────────────────────────────────────────────────────────────────────┘
```

## Why these choices

### One language, one program
The best open music-analysis tools are Python: **librosa** (ISC), **Demucs**
(MIT) for source separation and Spotify's **basic-pitch** (Apache-2.0) for
polyphonic transcription. Writing the game in Python too means the engine runs
in-process: no second program to bundle, launch or talk to.

The game uses **pygame-ce** (SDL2) for the window, drawing, input and file
drag-and-drop, **sounddevice** (PortAudio) for low-latency audio in and out, and
**python-rtmidi** for MIDI. All are cross-platform, ship as wheels, and have
licences compatible with both MIT and GPL-3.0 (pygame-ce is LGPL and dynamically
linked). PyInstaller turns it into a normal app folder per OS, which is what
Steam distributes.

An engine like Unreal was considered: it is far more than a note highway needs,
it is C++ and a very large toolchain, its licence is incompatible with releasing
the project under the GPL (MIT would still work), and it would still need the
Python analysis engine bundled beside it. Godot (MIT) is the natural upgrade
path if the visuals ever outgrow pygame; the engine, chart format and game logic
would carry over unchanged.

The heavy machine-learning parts are **optional extras**. Without them the
engine still works on numpy/scipy/librosa alone using signal-processing
fallbacks, and the chart records which backends produced it. Libraries with
non-commercial or AGPL terms (madmom's models, Essentia) are avoided.

### Decoding: ffmpeg
One decoder for every format: MP3, FLAC, AAC/M4A, ALAC, WAV, AIFF/AIFC, DSD
(DSF/DFF), Ogg Vorbis, Opus, WMA, APE, WavPack, TTA, CAF, Matroska/WebM audio and
the audio track of video files. The game never filters what a player imports.
Every imported song also gets a `mix.ogg` (and stems when separation ran) so
playback never depends on the original file.

## Engine stages

| Stage | With optional extras | Built-in fallback |
|---|---|---|
| Decode | ffmpeg | ffmpeg, or libsndfile for WAV/FLAC/AIFF/OGG |
| Separate | Demucs `htdemucs_6s`: drums, bass, guitar, piano, vocals, other | Harmonic/percussive split; bass = low-passed harmonic. Or stems you supply (`--stem`) |
| Beats | Beat This! (neural) | librosa beat tracker, snapped to attacks (≈5 ms); a per-frame tempo when the song clearly changes tempo |
| Bars | Beat This! downbeats; meter = the usual beats between them | 3 or 4 beats to the bar from where accents repeat; bar phase from chord changes + kick/bass attacks |
| Sections | Intro / Verse / Chorus / Bridge / Outro from repeated 4-bar blocks | same |
| Reference pitch | e.g. "recorded at A = 437.8 Hz" | same |
| Key | Krumhansl-Kessler profiles on chroma | same |
| Chords | Beat-synchronous chroma (C2 and up) vs overtone-aware templates, HMM-smoothed | same |
| Notes | basic-pitch per stem (polyphonic), Transkun and basic-pitch for keys; checked against the other stems | pYIN (monophonic, used for bass), starts snapped to attacks |
| Tuning | Each candidate tuning scored by how playable the part is | same |
| Frets | Dynamic programming over string/fret choices | same |
| Drums | Band-split onsets: kick, snare, hi-hat, crash | same |
| Difficulty | A first guess from each note's beat position; the game chooses the levels (`levels.gd`) | same |

**What runs where** (December 2026). The build for NVIDIA cards has Demucs, Beat This!, the chord, drum and piano models on
the card (`devices.py`; on an Apple processor only Demucs, the one that was tried there). PyTorch's coarser rounding on
NVIDIA cards (TF32) is switched off: with it, a song had one beat fewer than on the processor, and without it six songs had
the same beats to the last bit. A model the card can't run, for want of memory say or because the card is gone, runs on the processor instead.
faster-whisper stays on the processor (CTranslate2 wants CUDA 12, the rest is CUDA 13), and so do pYIN and basic-pitch.
Vocals need none of the other parts, so they're followed on a thread beside them, and the sound files are written while the
analysis goes on (`decode.py`, `Writer`). For a song of 2:40, on an RTX 5080 and a Ryzen with 32 threads: 43 s became 27
with the card, and 67 became 55 without it, with the same chart.

On the synthesized test song (known answers) the built-in path gets the key,
tempo, every chord with its timing, all 128 bass notes and the Drop D tuning
right. Its known weak spots are listed in the roadmap.

### Song structure
`engine/structure.py` cuts the song into four-bar blocks, starting at the bar where
the music changes most (so a two-bar intro doesn't shift every block). Two blocks
are the same part when their harmony matches beat for beat (chroma, without the
vocals when stems exist), they are about as loud, and their tone colour (MFCC)
matches: a chorus often has the verse's chords but a fuller, brighter sound. Runs
of the same block become one section; the loudest repeated part is the chorus, a
part that leads into each chorus is a pre-chorus, one-off parts are the intro,
bridge or outro. Songs where nothing repeats, or everything sounds the same, keep
"Bars 1–4" names. Tested on synthetic songs with known structure (4/4 and 3/4, a
chorus with the verse's chords).

### Techniques
`engine/techniques.py` reads a single-note line's attacks and pitch: a new note with no
pick attack (the string doesn't get louder) right after another is played with the
fretting hand: a hammer-on or pull-off, or a slide when it moves five frets or more or
is heard gliding. A slow glide up of up to two and a half steps from a picked note is a
bend; its in-between notes are folded back into it. Fret assignment keeps a legato note
on the string before it. In the game such notes count when their pitch is heard at the
right time (`Judge.legato`), since there's no attack to time them by.

### Tuning inference
For guitar and bass the engine tries each known tuning (E standard, E♭ standard,
Drop D, D standard, Drop C♯, Drop C, C standard, DADGAD, Open G, Open D, …),
lays the part out on the neck with the fret-assignment algorithm, and adds a
small preference for common tunings. Notes below a tuning's lowest string make it
lose heavily. Songs that hammer a low D pick Drop D; songs whose lowest note is
E♭ pick E♭ standard. Bands usually tune together, so a chord-only guitar part
follows the bass's tuning.

### Fret assignment
Simultaneous notes form events. For each event the engine lists every way to
play it (one note per string, higher notes on higher strings), then runs a
Viterbi pass that charges for stretch inside a chord, moving the hand between
events (cheaper after a long gap), high positions and skipped strings, with a
small bonus for open strings. Chord shapes are generated the same way, so chord
diagrams are correct in any tuning.

## Game

### Input
* **MIDI** (python-rtmidi): the Roland GO:KEYS and the Alesis Nitro Max are USB
  class-compliant, so no drivers are needed. MIDI guitar pickups work too.
  Devices can be plugged in while the game is running. Drums and pads are mapped
  to kit pieces through an editable map with **MIDI learn**.
* **Pad controllers** (Novation Launchpad Mini and similar): played as a
  finger-drumming instrument from the drum chart. In its Drum layout the Launchpad
  sends General MIDI drum notes, so it shares the e-kit map. The pad view draws
  the 8x8 grid and lights the pad to hit; an experimental option lights it on the
  device too.
* **Game controllers** (`controllers.gd`, set up in `screens/controller_setup.gd`): guitars and kits made for music
  games. No list of makes: the player shows each part once, and what the controller sent within 80 ms is kept as its code
  (`b3`, an axis past a point `a5>0.50`, or several together, as on kits where a pad and a cymbal share a colour's
  button). A kit's hits become the MIDI notes of the drum map, so everything after that is the same as for an e-kit; a
  missing cymbal or tom is stood in for by the pad of its colour (`STAND_INS`, `judge.drum_either`). A guitar's frets
  and strums go to the play screen and band mode as they are (`strummer.gd` says which note was meant; in a band each
  guitar has its own, told apart by the controller's id). `five_buttons.gd` puts the chart's real notes on the buttons: each phrase
  is weighed as a whole, so that the buttons go up where the tune does, the same chord is the same shape all through the
  song, and quick notes on Hard and Expert need no strum. Its scores are kept apart (`guitar-buttons`). In a band
  it's the player's input that puts a part on buttons (`Targets.build(..., "buttons")`), so real strings and controllers
  play side by side. Lessons are about real strings.
* **Audio** (PortAudio): one channel of an audio interface. Attacks are detected
  in the audio callback; pitch (YIN) and chroma are computed every frame.
* **Computer keyboard**: optional stand-in for keys and drums, for trying the
  game without hardware.

Guitar scoring is *verification, not transcription*: the game knows which note or
chord should sound, so it checks for the expected pitch (single notes) or most of
the expected pitch classes (chords) right after an attack inside the timing
window. That is far more reliable than recognising arbitrary polyphony live.

### Timing
Song time comes from PortAudio's DAC timestamps (which sample is reaching the
speakers now). On Windows the game uses WASAPI (about 20 ms output latency rather
than about 90 ms with the default MME). Input events carry their own timestamps
and are converted to song time, minus a player-set latency offset.

### Display modes
* **Names**: lanes are strings / keys / drums; every gem says what it is ("A",
  "Dm", "Snare"), and the panel under the highway says "Next: A — G string,
  fret 2" or "Next: G chord (G B D)".
* **Diagram**: guitar and bass switch to fret lanes that land on a drawing of the
  neck (strings sharing a fret share a striped gem); keys light up on a
  keyboard; drums light up on a kit; pads light up on the 8x8 grid.

### Capo
A tuning id of `capo:3` plays a guitar part in standard tuning with a capo there. Chords become
`chord_shapes.gd`'s open shape for the transposed root, or a barre chord where there is none; a part
written out note by note is re-fretted above the capo (`fretting.gd`). Targets keep the pitches that
sound, so judging needs no changes, while labels name the shape and the strings keep their names.

### Ratings
`ratings.gd` reads a part straight from the chart (under a millisecond a song). Speed sets the level:
the rate that 95% of two-second windows stay under, so one hard passage counts but one odd bar
doesn't. Coordination, barre chords, jumps, techniques and vocal range add to it.

### The play screen
`screens/play.gd` takes input to the judge and the playfield. Its parts are in `screens/play/`, each an
object with a reference to the screen: `results.gd` (the windows at the end), `pause_menu.gd`,
`listening.gd` (listening back) and `lesson_guide.gd` (a lesson's steps).

### Sounds for taps
`tap_sounds.gd` gives drums and keys a sound when they're played on the screen or the computer keyboard
(a kit from `kit_sounds.gd`, the pads' piano for keys). MIDI instruments make their own.

### Credits
`credits.gd` puts together the licence texts: our own, the fonts', Godot's parts (the engine lists them
itself) and the analyser's packages, from the `THIRD-PARTY.txt` that `scripts/collect_licences.py` writes
beside it when it's built.

### Song index
A chart is close to a megabyte, so lists don't read them. `song_index.gd` keeps a summary of every
song (title, key, parts, ratings) in `song-index.json` in the library, and reads a chart again only
when its time or size changes, on a thread as the game opens. `Songs.list_songs()` gives summaries
(`"summary": true`) in which each part keeps only its first note; `Songs.full(song)` reads the whole
chart, and the play, band, editor and song-details screens call it.

### Today's practice
`daily.gd` plans up to three steps: the next unfinished lesson, the hardest bars of the latest run
(`scores.data["trouble"]`, saved with the results), and the song closest to its next grade, or else
one not played yet. `main.gd` keeps the day's plan in the settings and marks steps done: a lesson or
song when it's finished, the bars after four times round.

### Hands-free
`hands_free.gd` sits under the buttons of the results, "song failed" and how-to-play windows. A choice
is a pause (0.8 s), two quick hits on one thing, and nothing else for 0.45 s, so playing on doesn't
make one. Touch and the computer keyboard don't count: they have the buttons.

### Screen readers
Godot 4.8 gives screen readers (through AccessKit: UI Automation on Windows) the buttons, fields and lists by
their own words. The rest needs help:
* A drawn picture (a chart, the tuner, the highway, the rating dots) sets its `accessibility_name` (and a
  `_description` where there's more to say) when it draws, and is presented as an image by
  `Unspoken.picture()`. Godot leaves out a plain Control otherwise, name or not.
* A button that shows only a sign (II, ▶ / ❚❚, + ½) gets a name through `Unspoken.sign()`, which also stops
  Godot reading the sign after it.
* Sound players are `QuietPlayer`s: Godot would give each a nameless group to read out.
* The message in the corner (`main.notify`) is a polite live region, read out as it comes up.
* Every ScrollContainer follows the focus, so moving through a long screen with keys brings the choice into
  view, and a screen reader can reach what's below.
* `check_layout.gd` reports a control without a name, a picture without a description and a ScrollContainer
  that doesn't follow the focus, on every screen in every language. `main.system_asks()` reads Windows'
  "animation effects" and contrast themes (1 yes, 0 no, -1 can't tell).

### Removed songs
`Songs.remove()` moves a song's folder into `.removed` in the library (on the same disk, so it's instant) with the
time, title and artist in `removed.txt`, so the bin is listed without reading charts; the index never reads it (no
chart.json at its top). A song with no such note (one that couldn't be written, or an older one with the time alone)
gets one when the bin is next listed, starting its 30 days then: it's never deleted for want of a time.
`Songs.restore()` moves it back under its old name when that's free, so its scores and setlist places find it again,
trying again for a moment if something holds a file. `Songs.empty_bin()` deletes what's older than 30 days when the
game starts; Delete in Recently removed asks first. `main.notify_undo()` gives the message an Undo button (and Ctrl+Z) while
it shows; the computer-keyboard instrument leaves keys with Ctrl, Alt or the Windows key alone.

### Songs to a folder and back
`song_folders.gd` copies song folders on a thread of its own (`main.folders`), out to a folder the player chooses
or into the library, with progress in the corner the imports use. A copy goes into `<name>.partial` with
chart.json last and is renamed when every file is there and the right size (trying again for a moment if a cloud
folder or virus scanner holds a file); `.partial` folders are cleared at the start and never indexed
(`song_index.gd`). In a folder the player chose, only those with the game's mark (`.riffline-copy`) are cleared:
another program's folder may happen to end so. A song is there already when its title, artist and length (within a
second) match; a song whose sound files aren't all there yet (a cloud folder still syncing) isn't brought in, and the
player is told to add it again later. What's in the other folder is read on the thread. Copied out, a folder is
named in the song's own alphabet; in the library it stays plain letters (it's the song's id). Each file is checked;
a full disk stops the copy (`pretend_room` for tests). The safe-saving's
`.new` and `.bak` files and the editor's draft stay behind.

### Listen, then play
`screens/play/by_ear.gd` runs the song two bars at a time on the loop the speed trainer uses: a pass with
autoplay on, the player's stem at full volume and the part played by the game (`VoiceTone` plays it while
`by_ear.listening()`), then a pass that's judged. `_finish_loop()` hands each pass's accuracy to it: 80 % moves on,
less listens again; after the last bars the whole song starts. Everything `say()` shows also goes to a hidden
live region (`play.speak()`), with each section's name as it starts and the result at the end.

### Without a mouse
* `main.focus_first()` chooses something on every screen when it opens, and `_keep_focus()` chooses again when a
  screen builds part of itself anew: what the screen's `focus_here()` returns, else its first list, else the first
  control below the heading (`HEADING`). Playing, band mode and the chart editor (`KEYS_OF_THEIR_OWN`) use the keys
  themselves, so only a window over the song (pause, results) gets the choice there, or a gamepad.
* The choice is given hidden (`grab_focus(true)`) until a key or a gamepad button is pressed (`showing_focus`), so
  mouse players don't see a ring on the first button.
* Esc does what the gamepad's B does: Back or Cancel, on every screen but those three.
* Godot leaves MenuButtons out of Tab and the D-pad: each gets `FOCUS_ALL`. A focused slider shows a knob with a
  blue ring (Godot draws nothing else); a focused list a blue edge.
* The kit layout's plan and the bar strip take keys: Enter picks up and puts down, the arrows move or step, Page
  Up and Down (the shoulder buttons) choose another drum.
* `check_layout.gd` reports a screen that opens with nothing chosen, and a control that Tab can't reach from there.

### Many songs, long songs
* `main.gd` loads a screen when it's first needed, and the likely ones (song list, playing, editor, settings, lessons) in
  the background while the menu shows: loading them all at once made the game take a second to start.
* The song index reads charts on every core, the first time or after an update that changes what it keeps.
* The song list keeps its order and what's searched in, and doesn't build the details again while somebody types.
* Undo in the chart editor keeps a copy of the part being changed, not of the whole song (the beat tools still copy
  everything).
* The scores are saved once however often it's asked for at the end of a song, from a copy, on another thread.

### When things go wrong
Nothing a player has made should get lost, whatever happens.

* **Saving** (`safe_file.gd`, `engine/files.py`): a file is never written over. The new one is written beside it, checked,
  and only then takes its place. Settings, scores, achievements, setlists and charts also keep the one before (`.bak`). A
  full disk leaves what was there, and the player is told.
* **Reading:** the first of them that's whole counts. A damaged file is set aside under another name
  (`scores.damaged-<when>.json`), never written over, and the player is told what has become of it, though not in the middle
  of a song. For a chart that can't be read, `chart.original.json` is the last resort.
* **Contents** (`shape.gd`, `chart_shape.gd`): files can also be whole but wrong: edited by hand, or a pack from somebody
  else. Models that look like the data say what's expected; what doesn't fit is left out or replaced, and the rest is used.
  Names of files in a chart that lead out of its folder are left out, so a pack can't have the game delete something else.
* **The chart editor** puts unsaved fixes by as `chart.draft.json` four seconds after a change and when the game is closed,
  and offers them the next time. `chart.draft.base` beside it says which chart.json it was made from: if that was changed since (notes added from a file, put back), the draft is set aside, not put over it; and nothing is put by when nothing changed.
* **Imports** are written down while they last (`user://importing.json`). If the game goes down, the next start clears away
  what was half done and offers to import the rest. An import only begins with 400 MB free.
* **Unplugged:** an instrument that disappears in the middle of a song pauses it. For MIDI the list of devices says so; a
  microphone or audio interface is silent to the last digit, which makes `live_audio.gd` look whether it's still there.

`godot/tests/check_damage.gd` damages charts, settings and scores at random and starts the game with them.

### Listening back
`take.gd` keeps a run in memory: MIDI notes with their velocity, or what the microphone heard, and
every judgement. To play it back, the notes become tracks as long as the song (a plain kit from
`kit_sounds.gd`, the pads' piano for keys) and the recording is laid along song time, and
`Transport.set_take` plays them as more stems, so their timing doesn't depend on the frame rate. A
second judge shows the same hits and misses. Nothing is written to disk unless it's saved.

Arriving samples are placed on the song's clock by its average over the last frames: read at the
moment a block arrives it can be most of a block out. The bot measures how far each note in the
recording is from when it was judged (`listen_back_ms`).

`take_file.gd` saves it. The same tracks, the pads' sounds and (if asked for) the song without the
player's part are voices of one `AudioStreamPolyphonic`, whose `mix_audio` is called directly, stopping
at each pad hit: nothing is played, a whole song takes a few seconds, and a pad lands on its sample. The
mix goes to a scratch file first, because how loud to make it is known only at the end. GDScript is far
too slow to touch every sample, so the engine does it: a sort finds the peak, a `Transform2D` is the
volume, and loading a floating-point WAV turns it into 16 bits. Sound recorded at less than full speed
keeps its pitch only at that speed, so it can't have the song behind it. MIDI files use the same tempo
map as an exported chart (`MidiExport.TickMap`). For an MP3 the game runs `riffline mp3`.

### Fonts for other alphabets
Barlow has Latin letters only. For menus in a language written otherwise (Russian, Greek, Arabic, Hebrew, Hindi, Thai,
Japanese, Korean, Chinese), `draw.gd` `set_fallbacks()` gives each of its five faces that language's Noto Sans as a
fallback (`D.FOR_LANGUAGE`), loaded in the background once the game has started. Each is a `FontVariation` as heavy
(and, where the font can, as narrow) as the face it stands in for, and leant like Barlow's italic for headings. Godot
takes the axes by name ("weight", "width"), not by the tags "wght" and "wdth", which leave a variable font at its
default: Thin, for the Japanese one. In a language in Latin letters nothing is added: Godot makes every line as tall as
the tallest of a font and its fallbacks (the Japanese one is much taller than Barlow), and song names and lyrics in
other alphabets are drawn by the system's fonts anyway, as before. A menu language in another alphabet needs its
screens checked at that height.

### Hearing your part
`part_sound.gd` turns the targets into tracks as long as the song, so their timing is exact at any speed: drums
and keys with the sounds of listening back, guitar and bass as plucked strings (a burst of noise going round a
delay as long as one swing, the rest of a sample made up by an all-pass filter so high notes stay in tune). The
densest four minutes take under a second. `part_player.gd` does it on a thread and again when the notes change:
another difficulty, Follow me, or a fix in the chart editor.

`note_cues.gd` makes note cues the same way: one stereo track at 11 kHz, each cue cut to end before the next, laid
along the song by appending bytes, so 20 minutes of busy drumming is made in about a tenth of a second. It plays on
the Music bus (Transport.set_tracks "cue") so it keeps its pitch at every speed; the Click bus doesn't. The ears and
the loudspeaker delay finder hear it as part of the song. Their sharp starts made the finder settle on the wrong
place more often, so for a microphone the cues stay quiet for the first 8 s it listens to songs each time the game is
started (`main.heard_for`), while the delay is found and put right; after that the cues are heard and the delay isn't
looked at again until the game is started again (`voice_tone.cues_heard()`). Not if the player set the delay. A
chord's cue is brought down to a single note's loudness, as its notes start together and their peaks add up. A guitar or bass
microphone beside loudspeakers can still take a cue for a note (a quarter beat early, 8 of 64 unplayed notes counted
in the test plays against 3), so `main.cue_headphones` suggests headphones; singing came out the same.

### Whole bars in the chart editor
`passage.gd` copies, pastes, silences and moves bars, and writes down what was played; `screens/editor/bar_tools.gd`
has the buttons. Places are counted in beats, so bars fit where they're pasted however the tempo moved, and a note
up to half a sixteenth early still belongs to the bar it leads into (in real charts they often are). A part made
only of chords becomes one where each chord says whether it's strummed (`strum`), so notes can stand beside it.

### Playing a part in
`recorder.gd` keeps what's played: MIDI notes as they come, and for guitar and bass the sound itself. Nothing is
decided while you play. `by_ear.gd` listens afterwards, when it's known where each stroke ends:

* A stroke is where much that's new appears all over the spectrum at once (spectral flux, 5 ms steps). Going by
  loudness missed soft low notes after bright ones. A click with nothing sounding after it is a muted string.
* What was ringing just before is taken off, note by note, and what's left is judged. Whether it's single notes or
  strums the player says: on real guitars every way of telling was wrong one time in four.
* A strum is one of the chords the part already has, the one written there if it's close. Naming chords with no
  such list was wrong one time in five even with clean sound.
* A pitch that moves on while the string still rings is a hammer-on or pull-off.

A voice is followed by its pitch, 80 times a second. The notes are the cheapest way through it, where being off a
semitone costs a little all the time and moving to another costs once: vibrato and slides stay in their note, a step
of a semitone doesn't. A breath or a consonant starts a note again. What somebody sings sharp or flat all along is
taken off first.

It runs on threads and takes about a second for ten bars. Then the notes go to the nearest sixteenth or triplet (or
stay put), get strings and frets with as little moving of the hand as possible, and their levels are chosen like
everybody else's.

### Hearing guitars and basses
On a real instrument strings ring into each other, so asking "what was that?" seldom gets a clean answer. But the game
knows what's due, so it asks "did *this* just start?". `string_input.gd` does it for the play screen and band mode, and
Tune asks the same about the string it's waiting for.

* `string_ear.gd` finds attacks by how much that's new appears all over the spectrum at once, 200 times a second, and
  measures every note's level just before and after each, so that what was ringing can be taken off. It looks at 21 ms
  at a time, and a low string takes longer than that to swing once: so on a bass an attack also has to bring something
  that wasn't there at any moment of the string's last swing.
* `note_check.gd` turns that into nine signs for a note or chord that's due: how much of what's new are its overtones,
  next to the notes beside it and to the likeliest of all, whether its own pitch is there or only a relative's, and so
  on. Small decision trees weigh them up (`note_check_weights.gd`, learned from real recordings by
  `scripts/measure_ears.py`).
* Each attack gets two looks. After 60 ms only what's beyond doubt counts, so most hits show quickly; after 128 ms the
  rest is decided. (A bass gets only the second: its strings have hardly swung by the first.) The further an attack is from the note's time, the surer it has to be: it may be the note before.
* A fret beside the right one sounds much like it. So if there's a clear pitch, and that's likelier still, it isn't a hit.
* Beside that, a string that sounds alone is known by its pitch, sooner still, and a pitch that moves without an attack
  is a hammer-on, pull-off or slide. One attack is never two hits.
* The same note or chord again brings little that's new, since the string was sounding already. Then it goes by what's
  heard: that note, clearer than the frets beside it, and nothing else that's new. In fast 16th notes the 128 ms hold
  two plucks, so there's a third look at only 60 ms.
* A sound card that can't keep up leaves moments out. The string goes on from elsewhere in its swing, and the click sounds
  like an attack. Two signs give it away: a corner in the sound far sharper than any near it, and nothing new after it
  (`StringEar.jump`, `fresh`). For a note plucked again there's a third: a pluck changes how the sound is made up, and in a
  string that only goes on everything fades alike (`changed`).

It takes about 5% of one processor core on a desktop PC.

### Hearing singers
`voice_ear.gd` looks at the spectrum 30 times a second for the pitch whose overtones are all there, with little between
them. `voice_input.gd` gives each look to the judge with the time it's from, so that it doesn't matter when it was
recognised. Rapped syllables come from the loudness (`live_audio.gd`), as long as somebody is there.

### Loudspeakers in the same room
A microphone hears the song too, with the part that's being played in it. But the game knows what it plays:
`live_audio.gd` captures that beside the microphone, sample for sample.

* **Whether, and how late:** `loopback.gd` compares a piece of the song with the microphone three times a second, by the
  timing in each part of the spectrum and not the loudness (GCC-PHAT). All the comparisons together have one sharp peak,
  right to a fraction of a millisecond, and with headphones or a cable none. (It's looked for halfway between two samples
  as well: a delay that ends there would be a third lower at both, and a chord the song repeats could win.) Two of the last
  sixteen comparisons have to show the same place each by itself: one sound in a quiet microphone that happens to match
  one in the song gives a peak so sharp that it stays the highest of the sum for seconds. Until it's sure (two to four
  seconds, up to ten or so beside somebody singing or in a room that echoes) `room.gd` guesses: by when what's new in the
  song is new in the microphone, in each part of the spectrum on its own.
* **How strongly, at each place in the spectrum** (`room.gd`): out of 150 moments of the last ten seconds in which the
  song sounded there, those where the microphone had least next to it are the song alone. Two limits keep the player out of
  that: a room has no high peaks, and loudspeakers bring back the whole song, not only the bass line somebody is playing
  along with. A place the song hasn't been at for ten seconds gets what's usual nearby. (Keeping what was last known
  there does as much against the song's own singer, but costs a real one who follows the tune twice as many notes.) Four
  moments are enough for a first idea (more than ten later on), so the count-in's clicks already say something about the
  room before the first note.

That much, and a margin, is taken off: from the spectrum a voice is looked for in, and from what an attack brought on a
guitar. There a note also has to be at least half the player's own. With headphones or a cable nothing comes back, so
nothing is taken off. A song that comes back more than 0.6 s late isn't recognised, and then everything counts as the
player's. What was found out about a room is kept until the game is closed, for the first seconds of the next song.

**The input delay, by itself.** Whoever plays along with loudspeakers plays along with what's heard in the room, and the
microphone hears that at the same moment. So the delay of the loudspeakers is the one Tune measures by having somebody
play (`live_audio.late()`). Tune can play a few peeps instead, and while playing a song the delay is allowed for as soon
as it's known, unless the player has set or tuned it (`Calibration.find_out`). In the first seconds `loopback.gd` can be
sure of the wrong place and put it right a few seconds on: in half the test plays of a late singer it first said 0.23 s,
the player's own voice against the song's, then 0.28 s, the loudspeakers. So the play screen looks again twice a second
and goes along with a change of 8 ms or more, as long as the delay is one the game found itself. When a while of song
goes by with no loudspeakers heard (headphones, a cable), a delay it found beside them is set aside
(`Calibration.set_aside`): otherwise every note would be judged that much early.

The test player's strings and voice go through a buffer that holds more than the silent audio driver takes at once (4096
samples). Its first one held 4095, so a sample was missing every 93 ms, and each of those clicks in a ringing string could
pass for a pluck.

The test plays beside loudspeakers (`playtest.gd`, `guitar-late` and the like) hold the song back exactly 100 ms on its
way to the microphone. They used to keep whatever more the first moments left, up to one buffer (93 ms), for the whole
song: then the delay found was right, but the test player, late by a fixed amount, was judged about 65 ms early.
`check_playtest.py` now fails a late play whose notes are judged more than 40 ms off on average.

**Recordings.** Afterwards there's time to take off the sound itself and not only its loudness (`without_song.gd`): in each
part of the spectrum the microphone is explained as well as can be by the song now and up to two looks before (least
squares over four seconds at a time, because two sound cards' clocks drift apart; moments that can't be explained
count for little: that's the player). What's still left of the song then goes by loudness. Parts played into the chart
editor (`by_ear.gd`) and takes to listen back to or save (`take.gd`) go through it. A minute of sound takes about four
seconds on a desktop PC, with all its cores.

### Quiet inputs
Sound cards differ tenfold in how much they give. What counts as silence therefore goes by the last six seconds: 3% of
the loud moments, and never more than the noise gate in Settings. If the player has raised that gate, it's used as it is.

### Attacks
For everything that isn't judged (menus, the tuner, the pitch shown), `live_audio.gd` notices an attack when the level rises well above what was ringing, which takes 10 to
30 ms over a ringing note. `_attack_age` then looks back for the first moment louder than a whole wave
before it, and that is the time the note is judged by.

Pitch is listened for from 70 Hz up on guitar, or from just under the lowest open string when the tuning goes
lower (`listen_for`): hearing lower takes longer, so it only goes as low as it must.

### Follow me
`follow.gd` looks at the last bars as each bar starts: 94% of at least 24 notes steps up a level, under
70% of the last four bars eases off, and a level that proved too hard takes longer to come back. The
change is made at the first bar line that isn't on screen yet. Such a run isn't a personal best.

### Levels that hands can play
The analyser writes down what it hears: a strummed chord is six notes over 60 ms, and a busy moment can have
five drums in it. `levels.gd` turns that into something to play when a song is opened, so it works for songs
imported long ago too. It takes 3 to 45 ms.

* Notes within half a sixteenth (35 to 80 ms; drums 50) are one strike, and start together.
* Each difficulty takes strikes by how much they matter: bar lines, beats, eighths, sixteenths, then louder
  ones. None comes sooner after the last than 0.385, 0.185 or 0.092 s (Easy to Hard), so a fast song has
  half notes on Easy, not quarters at a sprint. Where a part only plays off the beat, the best of that is kept.
* Easy is one string, or one finger a hand (the tune and the bass); Medium a power chord or three keys; Hard
  four notes. On drums there are two hands and a foot, at any level. A chord's frets and keys are within reach.
* What's left out gets `diff` 5. The editor lists those notes too, and can bring them back.

On the three test songs (docs/EVALUATION.md), strikes less than 80 ms after another went from 310 on Easy,
1,239 on Medium and 1,660 on Hard to none, over guitar, bass, keys and drums. Nothing is lost from the demo,
which was written to be played. Playing something the song has but the chart doesn't ask for never drains the
fail meter.

### Beat and bars
`beat_fix.gd` changes a chart's tempo, moves its sections onto the new bar lines and has the difficulty
levels chosen again (`levels.gd`). From taps it fits a straight line, then follows what's played from there to both ends of the song, so it keeps up with a band that
drifts.

### Menu sounds
`ui_sounds.gd` renders a few decaying tones when the game starts and plays them on the Effects bus for
every button and switch, and for results (higher grades climb further). Nothing plays during a song.

### Count-in
`count_in.gd` runs the song's bar lines back from its first downbeat and clicks the bar before the
music's first full one. The clicks are one piece of sound started with the clock, and the recording
starts as far in as the clock has got by the next block the sound card takes, so the two line up to a
few milliseconds whatever the frame rate. The metronome is another stem, kept together with the rest.

### Even volume
`engine/loudness.py` measures each mix's integrated loudness and peak, kept in the chart as
`audio.loudness`. The game plays every song at -14 LUFS (`Songs.gain_db`): loud ones come down,
quiet ones come up only as far as their peaks allow, so nothing is squashed or distorts. Songs
imported before this are measured once in the background (`riffline loudness <library>`).

### Two voices
pYIN follows one voice, and loses it when a second one sings along: the two together repeat at a pitch
nobody is singing. `engine/voices.py` takes the spectrum apart instead. It finds the pitch whose harmonics
explain most of each frame, takes those away and looks again (after Klapuri, 2006). pYIN's pitch is trusted
wherever it explains nearly as much as the best one: real voices have overtones that beat their own pitch.
Where a second pitch holds up for long enough, no further than a sixth away, that stretch has two voices: the
louder has the tune, the other goes into `tracks.vocals.harmony`. An echo of the last note isn't a voice: it's
the same pitch, dying away. On synthesized singers with a harmony 3 to 6 dB below the tune, pYIN alone gets 1
to 17% of the tune's time right and this 88 to 99%, with 91 to 98% of the harmony; a harmony 9 dB down is only
found about half the time. Real recordings: docs/EVALUATION.md. `tracks.vocals.listener` says which version
heard a song; the game offers to listen again to older ones (`riffline voices <song>`).

### Parts nobody plays
Separation returns every part, played or not. `engine/presence.py` compares each with the song's loud
passages: one that never comes within 30 dB is left out (no vocals; chords only for guitar and keys), and so
is a note more than 36 dB under, which is another instrument leaking in. Drum hits are judged by the second
either side, because a soft hi-hat between two kicks is real.

In a song of several parts `Struck` then looks at each guitar and keys note: its pitch has to get louder at its start, and
a fair share of that pitch has to be in its own part. On the guitar a repeat of a played note needn't get louder (riffs on
one string); on the keys one that doesn't is the same note ringing on, and makes it longer. For the keys
basic-pitch adds what the piano model misses, if it comes out of nowhere and is mostly in the keys' part. The limits are a
handful of numbers in that file, measured in docs/EVALUATION.md ("Guitar and keys in full mixes").

`notes.py` also notes how a note is sung: vibrato, a slide into it or a fall off it (`join_slides`).

In the game `harmony.gd` makes up a voice for songs without one: for every note of the tune an interval is
chosen, all together, by the cheapest way through (thirds are free; notes outside the key or the chord cost,
and so does moving more than the tune does). `guide_tone.gd` sings a part as one track along the song.

### Lyrics without times
`lyrics.py` matches plain text with the words the speech model hears in the vocals and takes their times. (Which language
they're in is decided by up to four half minutes of singing, when the first isn't clear.) Both are in
order, so it's the best way through: longer words count for more, a word heard nearly right for less, and words heard one
after the other as they're written for more again. A match with no other near it is chance and left out. If the rest
isn't one and a half times what the same words give in the opposite order, the text isn't what was heard (unless three
fifths of it was heard: a song can be one line over and over). The words in between go on as many unmatched words if
that's what was heard there, else over the notes, as far as there are about as many as they need; without the model, all
of them go over the notes, and the player is told so. What was heard stays in the chart (`heard`), so correcting a word
keeps the timing. Lyrics that came with times (`lyricsTimed`) keep those when a word is corrected (`corrected`).

### Words in any alphabet
`text.py` is for what comes from other programs. A lyrics file that isn't UTF-8 is read in the old code page that makes
the most sense of it (Japanese by its hiragana, Korean and Chinese by their everyday characters, the rest by which
letters a language uses and how often), and so are the texts of a MIDI file, all of them together, since a syllable
alone says too little. Titles that old taggers wrote as Western European ("Ñîëíöå") are put right. A file without tags
is taken as "Artist - Title".

Japanese and Chinese have no spaces, so each character is a word there, with its small kana and punctuation. A word
gets as many notes as it has syllables: groups of vowels in alphabets that write them all, characters in Japanese,
Chinese and Korean, and a guess by length where vowels are mostly left out. `lyrics.gd` draws lines from the right
where they're read from there. What the analyser prints for the game is always UTF-8.

The game's own typeface has Latin letters only; for others Godot uses the system's.

### Notes from a file
`score.py` reads MIDI files and MusicXML into one shape: parts with notes in quarter notes from the start,
repeats, endings, D.C. and D.S. written out, ties joined, transposing parts at the pitch they sound, tab
strings and frets, lyrics, chord symbols, tempo and meter. It needs no library. `guitarpro.py` does the same
for Guitar Pro's own files: bytes up to version 5, XML in an archive since. Dead notes and grace notes are left
out, tremolo picking is written out, and natural harmonics are at the pitch they sound, with the fret to touch.

`order.py` works out which bars are played when, for both. It writes the repeats out first, each bar with which
time it is and whether that's the last; a jump then goes on among the last times only, since repeats aren't
taken again after a D.C., and a coda goes back to the whole list.

`align.py` finds that in a recording. Both are cut into cells of a quarter of a beat. Each written part is
compared with its own separated sound (bass with bass, drums with drums by kick, snare and cymbals, the rest
with guitar, keys and the rest together): which notes sound, which start, how hard the attack is, and whether
the part plays at all. The last one matters most in songs of four chords: that the bass enters in bar 24 says
more about where you are than the chords do.

* The path through the cells follows the recording's own beats, so it's nearly straight however the tempo
  moves. Beats counted at half or twice the speed, or three in a bar of 6/8, are tried too, and so are even
  cells for playing too free to have a beat.
* Pausing or skipping a cell costs a little; jumping to another place in the score costs as much as a bar
  and a half of good fit, and less close by. That finds a verse too many or too few without hopping between
  two choruses that sound the same. Where the fit drops to half of what's usual, the recording has something the score hasn't, and
  nothing is written there.
* All twelve keys are tried. A tab is then tuned with the recording, not re-fingered: a score in E for a
  recording in E flat becomes E flat tuning with the same frets.
* Last, each beat moves by up to 70 ms (100 without beats) to where the written attacks fall on heard ones.
  The path waits at the score's last cell while the recording rings on after it; that isn't slow playing, so it's
  cut off, and so is a stray beat heard in the fade-out.

The match is how far the result stands above the same score played backwards, which has the same notes and
rhythms and as many chances to fit by luck. Under a half, the file is turned down. With only drums to go by
it can't be told, and the game says so.

`written.py` makes the chart's tracks from it, with the score's bars and chord symbols when it has them, and
keeps the old chart as `chart.original.json`. A file with no recording goes the same way with its own tempo,
and `band.py` plays it: every note from one made-up sound per pitch, nothing sampled.

### Rap
`engine/speech.py` decides, phrase by phrase, whether the vocals are sung or spoken. Sung notes
hold their pitch; speech slides through it. So a phrase is spoken when too little of its voiced time is at a
still pitch (the quicker the syllables, the more is asked for) and it has a clear syllable rhythm; it becomes
`tracks.vocals.spoken`. How fast the words come in the whole song counts too: with more than three syllables of them for each
second of voice a phrase may hold its pitch a little longer and still be rap, with fewer it has to glide more. So the
words are listened for (`pipeline.find_words`) before it's decided for good; without any it goes by the sound alone. A song with less than 8% of it spoken has none: a shout isn't a verse.
Syllables start where the vowel band gets louder fastest. The game draws them as tall blocks and
`Judge.speak` scores when each was said, or whether anything was said at all. The microphone side
(`live_audio.gd`) times syllables by counting samples: sound arrives in uneven chunks, and the
clock time a chunk turns up can be tens of milliseconds out.

### Look
`godot/scripts/draw.gd` holds the palette (near-black violet stage, magenta-to-coral for the
main action, cyan and gold accents), the Barlow fonts (Barlow Condensed ExtraBold Italic for
the logo, headings, scores and judgements) and drawing helpers (glowing text and lines,
gradients and gems). Drum notes are flat, matte circles (`note_disc`) that land on the
outline drawn on their drum (`note_target`): no highlights or reflections. `ui.gd` turns them into the theme
every screen uses:
slanted buttons that light up on hover and focus, glass panels, pill toggles and matching
pop-up windows. `backdrop.gd` is the stage behind every screen (spotlight beams, dust, a
vignette), dimmed while playing and still with "Reduce motion". While you play it follows
`stage_fx.gd`: the beams rise with the multiplier and swell on the beat (never more than three
times a second), and callouts mark multipliers, streaks and a full combo.

**Many at a time.** The Compatibility renderer sends only rectangles and shapes of up to four points together. For every
circle, smooth line, polygon or rounded box, the graphics driver makes a new shape in every picture, which is what kept
phones busy on the drum and pad screens (400 to 550 draw calls a picture; now 60 to 105, in a third to a sixth of the time).
So, where there are many:
* `shapes.gd` draws circles, smooth lines, the highway's notes and the tails of long ones from four shapes that are made
  once; a shader (`shapes.gdshader`) puts them in place. Call `flush()` before drawing anything else over them. A note's
  name can wait (`D.text(..., shapes)`): it's drawn when something is about to go over it, or at the end, so that the notes
  before and after it are still drawn together.
* `pads.gd` draws a controller's 64 pads as one shape that's made once for their size; the same shader
  colours them. Their names are only drawn again when they change. `keys.gd` does the same with a keyboard's keys, in
  two shapes: a white key and a black one.
* `draw.gd`'s `shaded()` draws a quad with a colour at each corner as two shapes of four points.

What stays the same isn't drawn again. The playfield has a few controls over and under it (`layer.gd`): one each for the
road, the fretboard or keyboard while nothing on it is lit, what's written on the keys, and the score. `keep()` says what
such a layer depends on, and it's only drawn again when that changes; `always()` is for the rest. Together with the shapes
above, this takes two thirds off the time a picture takes on the keys screen, and half on the guitar's (without the stage).

They must look exactly like the engine's own shapes: `tests/check_shapes.gd` compares both, pixel by pixel (GitHub runs
it too). `tests/measure_drawing.gd` says how long a picture takes on each screen, and what of it is the stage, the
playfield, the scripts and the graphics driver. Both need a window.

### Instruments of different sizes
* **Keyboards**: 25, 32, 37, 49, 61, 76 or 88 keys. The highway always shows the
  player's whole keyboard, so every lane ends on a real key. Charts keep real
  pitches; the game moves the part by octaves to fit: the whole song first (so
  melodies stay intact), then any chord or note still off either end, never
  folding two notes onto one key when a different shift avoids it. Octave
  buttons are handled with "- oct / + oct" or by detecting the lowest key.
* **Drum kits** have three highway styles:
  * **Your kit** (default): the kit is drawn on a floor in perspective, laid out
    like a 5-piece e-kit seen from above (modelled on the Alesis Nitro Max:
    hi-hat and module left, crash at the back, two toms over the kick, ride
    right, snare and floor tom at the front, both pedals). Every piece has its
    own track running straight back from it; notes travel down the track and
    land on the ring drawn on the piece: filling it is the moment to hit. (The
    Python prototype closes a ring in on the piece instead.) Tracks keep a constant 3D speed, so pieces further back get slightly
    less warning (still about 1.8 s). Piece positions live in `game/kit.py`
    (`KIT_MAP`), so other kit layouts are a table away.
  * **Lanes**: straight lanes in kit order (hi-hat, crash, snare, tom 1, kick,
    tom 2, floor tom, ride), each about as wide as its piece, funnelling into a
    drawing of the kit.
  * **Lanes, kick bar**: the same, with the kick as a bar across all lanes.

* **Your own guitar or bass** (`godot/scripts/fretting.gd`): a 7- or 8-string
  guitar, a ukulele, a 5- or 6-string bass. The game re-places every note with the
  engine's fret-assignment method (every fingering scored, Viterbi over hand
  position); the part first moves by whole octaves to fit, so melodies keep their
  shape. Ukulele chords are voiced from their chord tones on all four strings,
  since its G string is tuned high. Extra low strings get their own colours.
* **Pads as a keyboard** (`godot/scripts/melodic_pads.gd`): the keys part on the
  8x8 grid, a semitone per pad to the right and a fourth per row up. Every note
  can be on one or two pads; each chord gets the most compact shape near where the
  hand just was, and any pad with the right note counts.

### Practice and tutorials
* **Speed** 25–150 %, pitch preserved (phase vocoder, rendered in the background
  and cached per speed).
* **Mute your part**: with stems, your instrument's stem is turned down in the
  backing track.
* **Sections and loops**: the song's parts (Verse 1, Chorus 1...) from the engine,
  or 4-bar sections; loop any of them.
* **Wait mode**: the song stops at each note until you play it.
* **Speed trainer**: each clean pass (≥ 90 %) adds 5 % until full speed.
* **Learn this song**: a walkthrough generated from any chart: key, chords and
  tuning (with a tuner), then each section in wait mode, then up to speed,
  joining sections, then the whole song.
* **Tutorials**: built-in lessons with a metronome for guitar, bass, keys, drums
  and pads.

In the Godot client the same lessons live in `godot/scripts/lessons.gd`, the
Tutorials screen in `screens/lessons.gd` (a tick marks each finished lesson),
and the step runner in `screens/play/lesson_guide.gd`: a step card beside the highway while
playing, full-screen cards for "About this song" and tuning steps (with
`tuner.gd`), and "Next lesson" when one is done. `Lessons.judge_pass` holds the
pass rules (clean pass with the trainer: +5 %; reached the step's accuracy:
passed; else again). Tests on both sides pin the same lessons; singing and the capo
(a lesson's own `tuning`) are only in the Godot client.

## Repository layout

```
src/riffline/
  engine/        analysis (decode, analysis, chords, drums, fretting, notes, pipeline, presence,
                 separate, speech, voices, structure, techniques, theory); notes from files
                 (score, guitarpro, order, align, written, band)
  game/          the game (app, audio, midi, render, ui, targets, judge, lessons, importer, settings)
  game/assets/   built-in songs
  cli.py         `riffline` (game) and `riffline analyze|formats|info`
scripts/         demo-song synthesizer, headless screenshots
tests/           engine and game tests
docs/            architecture, chart format, roadmap, packaging
```
