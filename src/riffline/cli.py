"""Command line. `riffline` alone starts the game; subcommands run the engine.

    riffline                       start the game
    riffline analyze FILE          chart a song from the command line
    riffline formats               list importable audio formats
    riffline info                  show optional backends
    riffline evaluate DATASET DIR  measure the analyser against annotated recordings
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from . import __version__


COMPILES = ("analyze", "notes", "voices", "attach-audio", "evaluate")  # commands that use numba


def _gpu_name() -> str:
    """The graphics card separation runs on ("" for none: then it runs on the processor)."""
    try:
        import torch
    except ImportError:
        return ""
    try:
        return torch.cuda.get_device_name(0) if torch.cuda.is_available() else ""
    except Exception:  # (a driver that's too old, a library that's missing)
        return ""


def slugify(text: str) -> str:
    slug = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")
    return slug[:60] or "song"


def _progress(stage: str, fraction: float) -> None:
    print(f"[{fraction * 100:5.1f}%] {stage}", flush=True)


def cmd_play(args: argparse.Namespace) -> int:
    from .game.app import run

    return run(fullscreen=args.fullscreen)


def cmd_analyze(args: argparse.Namespace) -> int:
    from .engine import score, written

    source = Path(args.file)
    out = Path(args.output) if args.output else Path.cwd() / slugify(source.stem)
    report = None if args.quiet else _progress
    if source.suffix.lower() in score.EXTENSIONS:  # written music with no recording: the game's own band plays it
        try:
            _summary(written.make_song(source, out, title=args.title, artist=args.artist, progress=report), out)
        except ValueError as e:
            print(f"error: {e}", file=sys.stderr)
            return 1
        return 0
    from .engine.pipeline import Options, analyze

    stems = {}
    for item in args.stem or []:
        name, _, stem_path = item.partition("=")
        if not stem_path:
            print(f"--stem expects instrument=path, got {item!r}", file=sys.stderr)
            return 2
        stems[name.strip()] = stem_path.strip()
    options = Options(
        separation=args.separation,
        transcription=args.transcription,
        instruments=tuple(i.strip() for i in args.instruments.split(",") if i.strip()),
        stems=stems,
        title=args.title,
        artist=args.artist,
        lyrics=args.lyrics,
    )
    notes = Path(args.notes) if args.notes else score.beside(source)
    share = 0.8 if notes else 1.0
    chart = analyze(source, out, options, report and (lambda stage, done: report(stage, done * share)))
    if notes:
        try:
            written.attach(out, notes, progress=report and (lambda stage, done: report(stage, share + done * (1 - share))))
            chart = json.loads((out / "chart.json").read_text(encoding="utf-8"))
        except Exception as e:  # whatever was wrong with it, the song is fine without
            print(f"warning: {notes.name} wasn't used: {e}", file=sys.stderr)
    _summary(chart, out)
    return 0


def _summary(chart: dict, out: Path) -> None:
    key, tempo = chart["key"], chart["tempo"]
    print(f"\n{chart['song']['title']}  ->  {out}")
    print(f"  key {key['name']} ({key['confidence']:.0%}),  {tempo['bpm']:.1f} BPM,  "
          f"A4 = {chart['reference']['a4Hz']} Hz")
    for name, track in chart["tracks"].items():
        tuning = f", tuning {track['tuning']['name']}" if "tuning" in track else ""
        print(f"  {name:7s} {len(track['notes']):5d} notes, {len(track.get('chords', [])):4d} chords"
              f" ({track['source']}){tuning}")


def cmd_loudness(args) -> int:
    from .engine.loudness import add_to_song

    songs = []
    for folder in map(Path, args.folders):
        songs += [folder] if (folder / "chart.json").is_file() else sorted(p.parent for p in folder.glob("*/chart.json"))
    for song in songs:
        try:
            found = add_to_song(song, args.again)
        except Exception as problem:  # one unreadable song doesn't stop the rest
            print(f"{song.name}: {problem}", file=sys.stderr)
            continue
        if found:
            print(f"{song.name}: {found['lufs']} LUFS, peak {found['peakDb']} dB")
    return 0


def cmd_voices(args: argparse.Namespace) -> int:
    from .engine.voices import add_to_song

    try:
        result = add_to_song(args.folder, args.again)
    except (OSError, ValueError, KeyError) as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    print(json.dumps(result or {"notes": 0, "harmony": 0, "skipped": True}))
    return 0


def cmd_notes(args: argparse.Namespace) -> int:
    """`riffline notes FILE`: the parts in it. `riffline notes FILE FOLDER`: give them to that song."""
    from .engine import written

    try:
        if not args.folder:
            print(json.dumps(written.describe(args.file)))
            return 0
        use: dict[str, list[int]] | None = None
        for item in args.use or []:
            name, _, numbers = item.partition("=")
            use = {**(use or {}), name.strip(): [int(n) for n in numbers.split("+") if n.strip()]}
        result = written.attach(args.folder, args.file, use, _progress)
    except written.NoMatch as e:
        print(f"error: {e}", file=sys.stderr)
        return 3  # (the game says this in the player's language)
    except (OSError, ValueError, KeyError) as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    print(json.dumps(result))
    return 0


def cmd_lyrics(args: argparse.Namespace) -> int:
    from .engine.lyrics import attach
    from .engine.text import read

    try:
        text = sys.stdin.read() if args.file == "-" else read(args.file)
        result = attach(args.folder, text, args.source)
    except (OSError, ValueError, KeyError) as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    print(json.dumps(result))
    return 0


def cmd_attach_audio(args: argparse.Namespace) -> int:
    from .engine.media import attach_audio

    try:
        attach_audio(args.folder, args.audio, _progress)
    except RuntimeError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    return 0


def cmd_mp3(args: argparse.Namespace) -> int:
    from .engine.media import write_mp3

    try:
        write_mp3(args.source, args.out, args.title)
    except (OSError, RuntimeError, ValueError) as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    return 0


def cmd_formats(_: argparse.Namespace) -> int:
    from .engine.decode import AUDIO_EXTENSIONS, find_ffmpeg

    print("Riffline imports anything ffmpeg can decode. Common formats:\n")
    for ext, label in AUDIO_EXTENSIONS.items():
        print(f"  {ext:7s} {label}")
    print("\nffmpeg:", find_ffmpeg() or "NOT FOUND (only WAV, FLAC, AIFF, OGG, MP3 via libsndfile)")
    return 0


def cmd_info(args: argparse.Namespace) -> int:
    from .engine.decode import find_ffmpeg
    from .engine.notes import basic_pitch_available
    from .engine.separate import demucs_available

    if getattr(args, "json", False):  # for the game's importer
        import json

        from .engine.lyrics import transcriber_available

        print(json.dumps({"version": __version__, "ffmpeg": bool(find_ffmpeg()), "demucs": demucs_available(),
                          "basicPitch": basic_pitch_available(), "lyricsTranscription": transcriber_available(),
                          "gpu": _gpu_name()}))
        return 0
    print(f"riffline {__version__}")
    print(f"  ffmpeg       {find_ffmpeg() or 'not found'}")
    print(f"  demucs       {'installed' if demucs_available() else 'not installed (pip install riffline[separation])'}")
    print(f"  basic-pitch  {'installed' if basic_pitch_available() else 'not installed (pip install riffline[transcription])'}")
    return 0


def cmd_text(args: argparse.Namespace) -> int:
    from .engine.text import read

    try:
        print(json.dumps({"text": read(args.file)}))
    except OSError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    return 0


def main(argv: list[str] | None = None) -> int:
    # Song titles and tuning names (E♭) may not fit a legacy console code page. The game and other programs get
    # (and send) UTF-8 whatever the code page is.
    for stream in (sys.stdout, sys.stderr, sys.stdin):
        if stream is not None and hasattr(stream, "reconfigure"):
            stream.reconfigure(errors="replace", **({} if stream.isatty() else {"encoding": "utf-8"}))

    args_list = sys.argv[1:] if argv is None else argv
    if args_list[:1] == ["midi-out"]:  # the Godot game's MIDI output bridge (pad lights)
        from .midi_out import main as midi_out

        return midi_out()
    if args_list[:1] and args_list[0] in COMPILES:
        from .engine import compiled
        from .engine_main import cache_dir

        compiled.set_up(cache_dir() / "numba")
    if args_list[:1] == ["evaluate"]:  # the measurement tool has its own options
        from .evaluation.run import main as evaluate

        return evaluate(args_list[1:])

    parser = argparse.ArgumentParser(prog="riffline", description="Riffline: a rhythm game for real instruments")
    parser.add_argument("--version", action="version", version=f"riffline {__version__}")
    parser.add_argument("--fullscreen", action="store_true", help="start the game fullscreen")
    sub = parser.add_subparsers(dest="command")

    p = sub.add_parser("play", help="start the game (the default)")
    p.add_argument("--fullscreen", action="store_true")
    p.set_defaults(func=cmd_play)

    p = sub.add_parser("analyze", help="analyze an audio file into a song folder")
    p.add_argument("file", help="any audio file: mp3, flac, wav, aiff, m4a (aac/alac), dsf/dff, ogg, opus, wma …; "
                                "or a MIDI file or MusicXML score alone, which Riffline plays itself")
    p.add_argument("--notes", metavar="FILE", help="a MIDI file or MusicXML score with the song's exact notes "
                                                   "(default: one beside the recording with the same name)")
    p.add_argument("-o", "--output", help="output folder (default: ./<file name>)")
    p.add_argument("--separation", choices=["auto", "demucs", "none"], default="auto")
    p.add_argument("--transcription", choices=["auto", "basic-pitch", "builtin"], default="auto")
    p.add_argument("--instruments", default="guitar,bass,keys,drums,vocals")
    p.add_argument("--lyrics", help="lyrics to use (.lrc with times, or plain text); default: an .lrc/.txt beside the file, or its tags")
    p.add_argument("--stem", action="append", metavar="INSTRUMENT=FILE",
                   help="use a stem you already have (e.g. from your own multitrack) instead of separating; repeatable")
    p.add_argument("--title", help="song title (default: from the file's tags, else its name)")
    p.add_argument("--artist", help="artist (default: from the file's tags)")
    p.add_argument("-q", "--quiet", action="store_true")
    p.set_defaults(func=cmd_analyze)

    p = sub.add_parser("video", help="convert a video to a song background (Ogg Theora)")
    p.add_argument("source")
    p.add_argument("out")
    p.set_defaults(func=lambda a: (__import__("riffline.engine.media", fromlist=["x"]).convert_video(a.source, a.out), 0)[1])

    p = sub.add_parser("attach-audio", help="give a shared song pack your own copy of its audio")
    p.add_argument("folder")
    p.add_argument("audio")
    p.set_defaults(func=cmd_attach_audio)

    p = sub.add_parser("lyrics", help="give an analysed song lyrics (.lrc or text; - reads them from stdin)")
    p.add_argument("folder")
    p.add_argument("file")
    p.add_argument("--source", default="provided", help="where they came from (shown in the game)")
    p.set_defaults(func=cmd_lyrics)

    p = sub.add_parser("notes", help="exact notes for an analysed song from a MIDI file or MusicXML score")
    p.add_argument("file", help=".mid, .midi, .kar, .musicxml, .xml or .mxl")
    p.add_argument("folder", nargs="?", help="the song's folder (without it: list the file's parts)")
    p.add_argument("--use", action="append", metavar="INSTRUMENT=PART",
                   help="which part is for which instrument, e.g. guitar=2 or keys=0+1; repeatable (default: by their names)")
    p.set_defaults(func=cmd_notes)

    p = sub.add_parser("loudness", help="note how loud analysed songs are, so the game can even them out")
    p.add_argument("folders", nargs="+", help="song folders, or a library folder holding them")
    p.add_argument("--again", action="store_true", help="measure songs that already have it")
    p.set_defaults(func=cmd_loudness)

    p = sub.add_parser("voices", help="look for harmonies in an analysed song's separated vocals")
    p.add_argument("folder")
    p.add_argument("--again", action="store_true", help="even if it has been done")
    p.set_defaults(func=cmd_voices)

    p = sub.add_parser("formats", help="list importable audio formats")
    p.set_defaults(func=cmd_formats)

    p = sub.add_parser("text", help="what a text file says, whatever encoding it's in (for the game's lyrics window)")
    p.add_argument("file")
    p.set_defaults(func=cmd_text)

    p = sub.add_parser("mp3", help="turn a WAV into an MP3 (the game does this with a saved performance)")
    p.add_argument("source")
    p.add_argument("out")
    p.add_argument("--title", default="", help="the title a music player shows")
    p.set_defaults(func=cmd_mp3)

    p = sub.add_parser("info", help="show which optional backends are installed")
    p.add_argument("--json", action="store_true", help="machine-readable output")
    p.set_defaults(func=cmd_info)

    args = parser.parse_args(argv)
    if args.command is None:
        args.func = cmd_play
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
