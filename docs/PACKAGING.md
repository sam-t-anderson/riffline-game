# Packaging and Steam

Not built or tested yet; this is the plan for 0.3.

## Desktop builds
PyInstaller makes a self-contained app folder per OS. Build on each OS (or in CI
runners for Windows, macOS and Linux); it does not cross-compile.

```bash
pip install -e ".[dev]"
pyinstaller --name Riffline --windowed --noconfirm \
  --collect-data riffline --collect-data librosa \
  --collect-submodules sounddevice --collect-binaries _sounddevice_data \
  src/riffline/__main__.py
```

Things to check when this is first run:
* librosa pulls in numba/llvmlite; PyInstaller's contrib hooks cover them, but
  test an import on a clean machine.
* `multiprocessing.freeze_support()` is already called, so song import (which
  runs the engine in a child process) works in a frozen app.
* Bundle an ffmpeg binary next to the executable and point `RIFFLINE_FFMPEG` at
  it, or ship `imageio-ffmpeg`. Use an LGPL build of ffmpeg if the project is MIT.
* Linux needs `libportaudio2` and ALSA at runtime (Steam Runtime provides ALSA).
* macOS: the app must declare microphone use (`NSMicrophoneUsageDescription`) so
  the audio-interface input works; sign and notarize the build.
* Optional Demucs/basic-pitch add hundreds of MB to gigabytes (PyTorch). Ship the
  base game without them and offer them as an in-game download.

## The analyser for the Godot game

The Godot game imports songs by running the analysis engine. So players don't
need Python, a release ships it as a standalone program, `riffline-engine`
(`riffline-engine.exe` on Windows), built with PyInstaller from
`src/riffline/engine_main.py`:

```bash
pip install -e ".[dev]"
python scripts/build_engine.py                 # base: dist/riffline-engine/
python scripts/build_engine.py --full          # + Demucs and basic-pitch, weights included
python scripts/build_engine.py --ffmpeg PATH   # ship an ffmpeg beside it
python scripts/package_game.py --godot PATH    # export the game with the analyser in it
```

`build_engine.py` finishes by running the result with Python removed from the
PATH (`info --json`, then a full analysis of the demo song). CI builds the base
analyser on Linux whenever the engine changes on `main`, and on Windows and (if
ticked) macOS when you run it by hand: Actions > Song analyser > Run workflow
(`.github/workflows/engine.yml`). Each build is attached to its run.

| | Size (Windows) | What it does |
|---|---|---|
| base | about 265 MB | every song, with the built-in methods (bass notes, guitar and keys chords, drums) |
| full | about 840 MB | adds stem separation and note-by-note guitar and keys; weights included (53 MB), never downloads anything |

Most of the base size is numba's compiler (librosa needs it); most of the full
size is PyTorch (CPU only).

**Where the game looks for it** (`godot/scripts/importer.gd`):
`riffline-engine/` beside the game executable, or beside it directly; on macOS
`Riffline.app/Contents/Resources/riffline-engine/`; when run from the Godot
editor, the repo's `dist/riffline-engine/`. Then the `riffline-engine` and
`riffline` commands, then `python -m riffline`, and first of all any command
set under Settings > Song analyser.

**What a frozen analyser does differently** (`engine_main.py`): it uses an
`ffmpeg` beside itself; writes numba's cache and any model downloads to the
user's cache folder (`%LOCALAPPDATA%\Riffline\cache`, `~/Library/Caches/Riffline`,
`~/.cache/riffline`), since the install folder may be read-only; and with a
`models/` folder beside it (the full build) it works offline.

**ffmpeg:** without it, MP3, FLAC, WAV, AIFF and Ogg still import (libsndfile is
built in); AAC/M4A, ALAC, DSD, WMA and the rest need it. Ship an **LGPL** build
(CI fetches one from BtbN/FFmpeg-Builds for Windows and Linux) and include its
licence and a source link. A GPL build (like most ffmpeg downloads) would also
oblige you to offer its source code.

**Verified on Windows 11:** the base build imported an M4A from inside the game
with no Python and no ffmpeg on the system, using only the analyser beside the
game executable, with live progress. The full build separated and transcribed
the same file offline from its bundled weights, with no model cache on the
machine (12 s for a 20 s clip). Not yet built or run on macOS or Linux
(CI will be the first run), and `package_game.py` hasn't been run because it
needs Godot's export templates.

**macOS signing:** the analyser contains its own executables and libraries;
sign every one of them (`codesign --deep` is not enough for notarization: sign
inside-out with the hardened runtime), then sign and notarize the app.

## Steam
* A Steamworks partner account and the Steam Direct fee per app are required,
  including for free games.
* Upload each OS's build folder as a depot with SteamPipe; set the launch
  options to the Riffline executable.
* The game only plays files the player imports. It ships no commercial music
  and doesn't filter what can be imported, like other games on Steam that play
  the player's own music files.
* Steamworks features (achievements, cloud saves) can be added with a Python
  binding such as `steamworks` / SteamworksPy later; the game runs without them.

## Licence
Riffline is MIT-licensed. MIT was chosen over the GPL because Steam features
(achievements, cloud saves) need Valve's proprietary Steamworks library, which a
GPL program can only use with an added linking exception; MIT has no such
conflict and still lets anyone reuse the code.

`build_engine.py` gathers the licence texts of the Python packages in the analyser into
`THIRD-PARTY.txt` beside it (`scripts/collect_licences.py`) and says if one is missing or if the
ffmpeg is a GPL build. The game shows them, its own and Godot's under Credits.

Release builds must include the licence notices of bundled components: pygame-ce
and SDL (LGPL-2.1 / zlib; ship them as separate libraries, as PyInstaller's
one-folder build does), PortAudio, RtMidi, numpy, scipy, librosa, libsndfile,
and ffmpeg (use an LGPL build). The full analyser also bundles PyTorch (BSD),
Demucs, basic-pitch, Beat This!, lv-chordia and Transkun (MIT or Apache-2.0), and for
lyrics faster-whisper, CTranslate2 (MIT), the Whisper "small" model (MIT) and PyAV
(BSD; its wheels carry FFmpeg libraries: check their licence before shipping).

The Godot game bundles the Barlow and Barlow Condensed typefaces (© 2017 The Barlow
Project Authors, SIL Open Font License 1.1): `godot/assets/fonts/OFL.txt` ships inside
every export (the presets' include filter) and its text belongs in the store listing's
third-party notices. The OFL allows bundling the fonts in a commercial or free game;
they may not be sold on their own.

The full Windows analyser is about 1.6 GB (the game itself about 110 MB). lv-chordia's
weights are pip *data files* (`<prefix>/share/lv-chordia/cache_data`), not package
files: `build_engine.py --full` adds them, and its self-test fails if the demo comes out
without chords, because without its weights lv-chordia runs on untrained networks
instead of failing.

The drum model (`src/riffline/engine/drums.pt`, made by `scripts/train_drums.py`)
was trained on the Groove MIDI Dataset (Gillick et al., Google Magenta) and the
StemGMD single hits (Mezza et al.), both CC BY 4.0: keep this attribution in the
credits of any build that ships it.
