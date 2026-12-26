# Packaging and Steam

## A Windows build, start to finish

```bash
pip install -e ".[dev]"
python scripts/build_engine.py --ffmpeg PATH/TO/bin/ffmpeg.exe    # add --full for the trained models
python scripts/package_game.py --godot PATH/TO/godot --zip
```

That makes `build/windows/` (the game, the analyser, a READ ME and the licence) and
`build/Riffline-<version>-windows-x64.zip` with the same in a folder called Riffline. Nobody who
plays it needs Python, Godot or ffmpeg.

What has to be fetched first, once:
* **Godot's export templates** (Editor > Manage Export Templates, 1.35 GB for every platform). For
  Windows alone only `windows_release_x86_64.exe` is needed, 37 MB of that archive, in
  `%APPDATA%/Godot/export_templates/4.8.stable/`, or in `editor_data/export_templates/4.8.stable/`
  beside a Godot with an empty file called `._sc_` next to it, which then keeps to its own folder.
* **An LGPL ffmpeg**: the "lgpl-shared" zip from BtbN/FFmpeg-Builds.

**The finished game checks itself.** `package_game.py` ends by running the exported program with no
Python, ffmpeg or settings of this computer's (`godot/scripts/self_check.gd`): the demo's sounds, the
fonts, the licences, the analyser beside it, then an M4A imported, played and saved as an MP3. It
fails the build if any of that does. This is how the first export was found to have left the demo's
sounds out: Godot replaces imported files with its own copies, and the game reads a song's `.ogg`
files itself, so theirs say `importer="keep"`.

**Not signed.** Windows SmartScreen warns about programs from publishers it doesn't know ("More info",
then "Run anyway"). A code-signing certificate, or selling through Steam, avoids that.

## A Linux build (Steam Deck included)

GitHub makes it: Actions > **Linux game** > Run workflow (`.github/workflows/linux.yml`; it also runs by itself when
what goes into a build changes on `main`). The finished `Riffline-<version>-linux-x64.tar.gz` stays attached to the run
for five days. The steps are the ones above; what's different on Linux:

* **It's built on an old system, to run on newer ones.** A program needs the glibc it was linked against or a newer
  one, so the analyser is built in the `manylinux_2_28` container with `uv`'s Python, which asks for even less.
  `scripts/check_linux_build.py` reads every program and library in the build and fails if one needs a glibc newer than
  2.34, or a library that is neither in the build nor on every Linux. (Godot 4.8's own program asks for 2.34, from 2021:
  Ubuntu 22.04 and Debian 12 have it, Debian 11 hasn't. The analyser needs only 2.28.)
* **A `.tar.gz`, not a zip:** it keeps what may be run, and links between libraries.
* **ffmpeg's libraries are in `ffmpeg/lib`, its programs in `ffmpeg/bin`:** a shared build looks for them in `../lib`.
* **The exact packages** are in `scripts/full-build.txt`, and `scripts/fetch_models.py` gets the trained models and checks
  that they're the ones the analyser was tested with.
* **It's tried on other systems too:** `scripts/try_linux.sh` unpacks it on Arch (what SteamOS is made from), Debian,
  Ubuntu and Fedora, none with Python or ffmpeg, and has it check itself there, importing a song included.
* **It's opened in a window too** (drawn by the processor), without sound and with a sound server, and has to hear a tone
  that's played into its microphone (`godot/tests/check_microphone.gd`). The pictures it takes are attached to the run.
  GitHub's machines have no MIDI, so that needs a real computer.

On a Steam Deck: unpack it in Desktop Mode, right-click `Riffline.x86_64`, **Add to Steam**.

## A Mac build

GitHub makes this one too, but only when asked: Actions > **Mac game** > Run workflow (`.github/workflows/mac.yml`). The
finished `Riffline-<version>-macos-arm64.zip` stays attached to the run for five days. What's different on a Mac:

* **Only for Apple processors** (M1 and later), macOS 14 or later: PyTorch has no newer build for Intel ones, and its
  packages ask for macOS 14. `scripts/check_mac_build.py` reads every program and library in the app and fails if one asks
  for a newer system, or for a library that is neither in the app nor part of macOS.
* **One app.** The analyser is inside, in `Riffline.app/Contents/Resources/riffline-engine`. It goes in after Godot has
  signed the app, which breaks the seal, so the app is signed again, with no name (`codesign --sign -`): a Mac with an Apple
  processor runs nothing without a seal.
* **ffmpeg is made there,** from its own source, since nobody offers one for Macs without its GPL parts.
* **Packed with `ditto`,** which keeps the links between libraries and what may be run.
* **Tried on macOS 15 and the newest GitHub has** (`scripts/try_mac.sh`), on machines with nothing of ours: it checks
  itself, importing a song included, and takes a picture of every screen in a window. Not tried: a real microphone, an
  audio interface or a MIDI instrument, and macOS 14, which GitHub has no machines for any more.
* **macOS holds it back the first time.** Without an Apple account ($99 a year) the app can't be signed with a name and
  looked over by Apple. Whoever downloads it has to allow it in System Settings > Privacy & Security; the read-me beside
  the app says how. Allowed once, the analyser inside runs too (tried in December 2026 on macOS 26, by setting the mark
  that macOS sets then).

The version is in `src/riffline/__init__.py`, `pyproject.toml`, `godot/project.godot` and
`godot/export_presets.cfg`; a test checks that they agree.

## The older Python game
PyInstaller makes a self-contained app folder per OS. Build on each OS; it does not cross-compile.
This hasn't been built or tested: the Godot game is the one to ship.

```bash
pip install -e ".[dev]"
pyinstaller --name Riffline --windowed --noconfirm \
  --collect-data riffline --collect-data librosa \
  --collect-submodules sounddevice --collect-binaries _sounddevice_data \
  src/riffline/__main__.py
```

* Linux needs `libportaudio2` and ALSA at runtime (Steam Runtime provides ALSA).
* macOS: the app must declare microphone use (`NSMicrophoneUsageDescription`) so
  the audio-interface input works; sign and notarize the build.

## The analyser for the Godot game

The Godot game imports songs by running the analysis engine. So players don't
need Python, a release ships it as a standalone program, `riffline-engine`
(`riffline-engine.exe` on Windows), built with PyInstaller from
`src/riffline/engine_main.py`:

```bash
pip install -e ".[dev]"
python scripts/build_engine.py                 # base: dist/riffline-engine/
python scripts/build_engine.py --full          # + Demucs and basic-pitch, weights included
python scripts/build_engine.py --ffmpeg PATH   # ship that ffmpeg with it
python scripts/package_game.py --godot PATH    # export the game with the analyser in it
```

`build_engine.py` finishes by running the result with Python removed from the
PATH (`info --json`, a full analysis of the demo song as a tagged M4A, and an MP3), and fails
if any trained model in it breaks. CI builds the base
analyser on Linux whenever the engine changes on `main`, and on Windows and (if
ticked) macOS when you run it by hand: Actions > Song analyser > Run workflow
(`.github/workflows/engine.yml`). Each build is attached to its run.

| | Size (Windows) | What it does |
|---|---|---|
| base | about 430 MB, 160 MB of it ffmpeg | every song, with the built-in methods (bass notes, guitar and keys chords, drums) |
| full | about 1.8 GB | adds stem separation, better beats and chords, note-by-note guitar and keys, and lyrics heard in the vocals; every model included, never downloads anything |

Most of the base size is ffmpeg and numba's compiler (librosa needs it); most of the full size is
PyTorch (CPU only) and the lyrics model (486 MB).

**Code compiled on the player's computer.** numba compiles some of librosa the first time it's used and keeps the
result. Two analysers saving the same function at the same moment can leave files that don't belong together, and
every import after that crashes, so each running one has a numbered folder of its own with a lock
(`engine/compiled.py`). They are with the analyser's other files (`%LOCALAPPDATA%\Riffline\cache\numba` on
Windows) and can be deleted at any time.

**What the full build is made with.** On Python 3.12 and newer `pip install ".[separation,transcription,models,lyrics]"`
can't be followed to the letter, because basic-pitch asks for an old TensorFlow it doesn't need.
Install its packages with `--no-deps` and leave out TensorFlow, `ncls` (training only) and `av`.
PyAV's wheels carry GPL libraries (x264, x265); faster-whisper only needs the name to exist, and the
analyser provides it (`lyrics.py`). The model files come from each project's own cache: analyse one
song first, or set `HF_HOME` to a folder that has them.

**Where the game looks for it** (`godot/scripts/importer.gd`):
`riffline-engine/` beside the game executable, or beside it directly; on macOS
`Riffline.app/Contents/Resources/riffline-engine/`; when run from the Godot
editor, the repo's `dist/riffline-engine/`. Then the `riffline-engine` and
`riffline` commands, then `python -m riffline`, and first of all any command
set under Settings > Song analyser.

**What a frozen analyser does differently** (`engine_main.py`): it uses the
`ffmpeg/` folder beside itself; writes numba's cache and any model downloads to the
user's cache folder (`%LOCALAPPDATA%\Riffline\cache`, `~/Library/Caches/Riffline`,
`~/.cache/riffline`), since the install folder may be read-only; and with a
`models/` folder beside it (the full build) it works offline.

**ffmpeg:** without it, MP3, FLAC, WAV, AIFF and Ogg still import (libsndfile is
built in); AAC/M4A, ALAC, DSD, WMA and the rest need it, and so do titles, artists and lyrics from a
file's tags (`ffprobe`). Ship an **LGPL** build: a GPL one (like most ffmpeg downloads) would also
oblige you to offer its source code. A "shared" build is best. `build_engine.py` takes ffmpeg,
ffprobe, the libraries they share and the licence from it, half the size of two static programs, and
the LGPL asks that its libraries can be swapped.

**Verified (December 2026):** both builds on Windows 11, made and checked as above, and the full one on Linux (see *A
Linux build*) and inside its app on macOS (*A Mac build*).

**macOS signing:** the analyser contains its own executables and libraries;
sign every one of them (`codesign --deep` is not enough for notarization: sign
inside-out with the hardened runtime), then sign and notarize the app.

## The analyser as a download

A game can ship without the analyser and fetch it from Settings → Song analyser (`godot/scripts/engine_download.gd`),
or fetch the faster build for an NVIDIA graphics card (RTX, or GTX 16; CUDA 13 needs Turing or newer). Make the
downloads with

```bash
python scripts/build_engine.py --full --ffmpeg <ffmpeg>                         # dist/riffline-engine
python scripts/package_engine.py --engine dist/riffline-engine --out downloads/
# the GPU build: the same, from a Python with PyTorch for CUDA (torch 2.16.0+cu132 and NVIDIA's libraries);
# its own check fails if it can't use this computer's card. Package it with that same Python:
python scripts/build_engine.py --full --ffmpeg <ffmpeg> --dist dist-gpu
python scripts/package_engine.py --engine dist-gpu/riffline-engine --gpu nvidia --out downloads/
```

and put everything in `downloads/` (the zips, `manifest.json` and `nvidia-terms.txt`) where `EngineDownload.SOURCE`
points: the release `analyser-<version>` of github.com/sam-t-anderson/riffline-game. (Only `manifest.json` says what the
game offers: leave a build out of it and it isn't offered.) `package_engine.py` ends with the manifest's own SHA-256: that
goes into `EngineDownload.MANIFEST`, and a game accepts no other manifest. So a published manifest never changes: an
analyser that's newer gets a release of its own, and the game's next version points there. The game fetches 32 MB at a time, goes on from the last
whole piece after a dropped connection, checks the SHA-256 in the manifest and unpacks into the computer's own app data
(`%LOCALAPPDATA%\Riffline\riffline-engine` on Windows, not the roaming profile), where the importer looks. A build for the
graphics card goes before an analyser that came with the game, while it's of the release that game goes with
(`download.json` in its folder says which it is). A file in a GitHub release must be under 2 GiB.

**NVIDIA's libraries are never published by us.** They're under NVIDIA's own licences (the CUDA Toolkit's, cuDNN's,
cuSPARSELt's), so `package_engine.py` leaves them out of the zip, and refuses to make one with a stray file of NVIDIA's in
it (CTranslate2 and PyTorch each bring one along; `build_engine.py` drops them). The manifest lists instead the packages
NVIDIA publishes on pypi.org that have them, by SHA-256: 11 packages, 1.69 GB. In the game the player sees NVIDIA's licences
(`nvidia-terms.txt`: their texts as they come in those packages) and has to accept them; "No, thanks" is the answer
already chosen. Then the game fetches the packages from pypi.org's own servers (`also_from`: nowhere else is allowed), and
puts their libraries where the analyser looks (`_internal/nvidia`), their licences beside them. If NVIDIA's terms change with
a new release, the player is asked again.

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
lyrics faster-whisper, CTranslate2 (MIT) and the Whisper "small" model (MIT), without PyAV.

The Godot game bundles the Barlow and Barlow Condensed typefaces (© 2017 The Barlow
Project Authors, SIL Open Font License 1.1): `godot/assets/fonts/OFL.txt` ships inside
every export (the presets' include filter) and its text belongs in the store listing's
third-party notices. For other alphabets it bundles Noto Sans (© The Noto Project Authors;
the Japanese, Korean and Chinese faces © Adobe, from Source Han Sans; the same licence) as
nine variable fonts, 53.6 MB, from github.com/google/fonts (loaded only for menus in such a language): `godot/assets/fonts/noto/OFL.txt`
ships the same way and belongs in those notices too. The OFL allows bundling the fonts in a commercial or free game;
they may not be sold on their own.

lv-chordia's weights are pip *data files* (`<prefix>/share/lv-chordia/cache_data`), not package
files: `build_engine.py --full` adds them, and its self-test fails if the demo comes out
without chords, because without its weights lv-chordia runs on untrained networks
instead of failing.

The drum model (`src/riffline/engine/drums.pt`, made by `scripts/train_drums.py`)
was trained on the Groove MIDI Dataset (Gillick et al., Google Magenta), the
StemGMD single hits (Mezza et al.) and GuitarSet (Xi et al.), all CC BY 4.0: keep
this attribution in the credits of any build that ships it.
