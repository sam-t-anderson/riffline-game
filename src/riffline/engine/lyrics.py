"""Lyrics: read them from where the player keeps them, and line them up with the sung notes.

Riffline never fetches lyrics. They come from the player's own files: an .lrc or .txt next
to the audio (same name), the file's own lyrics tag, text pasted into the game, or (if the
optional transcription model is installed) the song's vocals themselves. They stay with the
song on the player's machine, and song packs leave them out unless the player says they
have the right to share them.

LRC lines carry times ("[01:02.50] words"), and enhanced LRC word times ("<01:02.80>").
Plain text has none. Where the optional model has heard words in the vocals, the text is matched
with those and takes their times (`matched`); the words in between, and all of them without the
model, are spread over the sung notes in order, weighted by syllables, so each syllable lands on a note.
"""
from __future__ import annotations

import bisect
import difflib
import re
import sys
import unicodedata
from dataclasses import dataclass, field
from pathlib import Path

from . import text as texts

from .files import write_json

LINE_TIME = re.compile(r"\[(\d+):(\d+(?:\.\d+)?)\]")
WORD_TIME = re.compile(r"<(\d+):(\d+(?:\.\d+)?)>")
HEADING = re.compile(r"\[[^\[\]]*\]")  # "[Chorus]", "[Verse 2]": nobody sings that
META = re.compile(r"^\[(ar|ti|al|au|by|length|re|ve|offset|#):?([^\]]*)\]\s*$", re.I)
HEARD = "heard in the vocals"  # where lyrics came from, when nobody gave any
TIMED = ("lrc file", "MIDI file", "sheet music", "Guitar Pro tab")  # sources that say when each word or line is sung
CLEARLY = 0.6  # with this much of the text heard in order, it's this song, however often its words come back
BY_CHANCE = 1.5  # this many times the words that match by chance have to match, or what was heard says nothing
UNTIMED_WORD = 0.45  # seconds, at most, for each word at a line's end that has no time of its own
HEARS = 0.9  # the share of a song's words that the model hears
NEAR = 0.25  # seconds a word can be heard from the start of its note
PHRASE_GAP = 0.6  # seconds of silence between sung notes that ends a phrase


@dataclass
class Line:
    text: str
    t: float | None = None  # when the line starts, if the lyrics say
    word_times: list[float | None] = field(default_factory=list)
    words: list[str] = field(default_factory=list)  # with a time each, when there are word times
    end: float | None = None  # when its last word ends, if the lyrics say

    def __post_init__(self) -> None:
        self.words = self.words or texts.words(self.text)


def parse(text: str) -> list[Line]:
    """LRC or plain text -> lines in singing order (blank lines dropped)."""
    if LINE_TIME.search(text):
        return parse_lrc(text)
    lines = [line.strip() for line in text.splitlines()]
    return [Line(line) for line in lines if line and not META.match(line) and not HEADING.fullmatch(line)]


def parse_lrc(text: str) -> list[Line]:
    offset = 0.0
    out: list[Line] = []
    for raw in text.splitlines():
        raw = raw.strip()
        meta = META.match(raw)
        if meta:
            if meta.group(1).lower() == "offset":
                try:
                    offset = float(meta.group(2)) / 1000.0  # ms; positive shows lyrics earlier
                except ValueError:
                    pass
            continue
        times = [int(m) * 60 + float(s) for m, s in LINE_TIME.findall(raw)]
        body = LINE_TIME.sub("", raw).strip()
        if not times or not body or HEADING.fullmatch(body):
            continue
        words, word_times = [], []
        # "<00:01.00> Hello <00:01.40> world": a time belongs to the word after it.
        pending: float | None = None
        spaced = False
        for token in re.split(r"(<\d+:\d+(?:\.\d+)?>)", body):
            stamp = WORD_TIME.fullmatch(token.strip()) if token.strip() else None
            if stamp:
                pending = int(stamp.group(1)) * 60 + float(stamp.group(2)) - offset
                continue
            spaced = spaced or token[:1].isspace()
            for k, w in enumerate(texts.words(token)):
                if k == 0 and spaced and words and texts.join([words[-1], w]) == words[-1] + w:
                    words[-1] += "\u3000"  # a space where these are usually written without one
                words.append(w)
                word_times.append(pending)
                pending = None
            spaced = token[-1:].isspace()
        for t in times:  # a line sung more than once has several times; word times move with it
            shift = t - times[0]
            out.append(Line(texts.join(words), max(0.0, t - offset),
                            [w + shift if w is not None else None for w in word_times], list(words),
                            pending + shift if pending is not None else None))  # (a time after the last word ends it)
    return sorted(out, key=lambda line: line.t or 0.0)


def find(audio_path: str | Path, tags: dict | None = None) -> tuple[str, str] | None:
    """The player's lyrics for a song: (text, where from), or None."""
    p = Path(audio_path)
    for ext, kind in ((".lrc", "lrc file"), (".txt", "text file")):
        side = p.with_suffix(ext)
        if side.exists():
            try:
                return texts.read(side), kind
            except OSError:
                pass
    if tags and tags.get("lyrics"):
        return str(tags["lyrics"]), "the file's tags"
    return None


def _phrases(notes: list[dict]) -> list[list[dict]]:
    out: list[list[dict]] = []
    for n in notes:
        if out and n["t"] - (out[-1][-1]["t"] + out[-1][-1]["d"]) < PHRASE_GAP:
            out[-1].append(n)
        else:
            out.append([n])
    return out


def _spread(words: list[str], notes: list[dict], start: float, end: float, line: int, count=texts.syllables) -> list[dict]:
    """Words over notes in order, by syllables; with no notes, evenly over [start, end)."""
    if not words:
        return []
    weights = [count(w) for w in words]
    total = sum(weights)
    out = []
    if notes:
        n = len(notes)
        at = 0.0
        for w, k in zip(words, weights):
            first = min(n - 1, int(round(at / total * n)))
            at += k
            last = max(first, min(n - 1, int(round(at / total * n)) - 1))
            t = notes[first]["t"]
            out.append({"t": round(t, 3), "d": round(notes[last]["t"] + notes[last]["d"] - t, 3), "text": w,
                        "line": line})
        # Words on the same note share it.
        for a, b in zip(out, out[1:]):
            if b["t"] <= a["t"]:
                b["t"] = round(a["t"] + 0.05, 3)
            a["d"] = round(min(a["d"], b["t"] - a["t"]), 3)
        return out
    span = max(0.3, end - start)
    at = 0.0
    for w, k in zip(words, weights):
        out.append({"t": round(start + at / total * span, 3), "d": round(k / total * span, 3), "text": w, "line": line})
        at += k
    return out


def _filled(times: list, start: float, end: float, said: float | None = None) -> list[float]:
    """Word times with the missing ones (the other characters of a timed Japanese or Chinese word, say) spread evenly
    between the known ones around them, so they stay in order. `end`: when the next line starts, which can be long
    after this one is over; `said`: when this one ends, if the lyrics say."""
    out = list(times)
    i = 0
    while i < len(out):
        if out[i] is not None:
            i += 1
            continue
        j = i
        while j < len(out) and out[j] is None:
            j += 1
        before = out[i - 1] if i > 0 else start
        after = out[j] if j < len(out) else said if said is not None else \
            min(max(end, before + 0.3 * (j - i)), before + UNTIMED_WORD * (j - i + 1))
        after = max(after, before)
        if i == 0:  # the line starts with them: the first one at the line's start
            step = (after - before) / (j - i + (1 if j < len(out) else 0))
            for k in range(i, j):
                out[k] = before + step * (k - i)
        else:
            step = (after - before) / (j - i + 1)
            for k in range(i, j):
                out[k] = before + step * (k - i + 1)
        i = j
    return out


def _plain(word: str) -> str:
    """A word as it's compared: no capitals, accents or punctuation."""
    return "".join(c for c in unicodedata.normalize("NFKD", word.casefold()) if c.isalnum())


def _alike(a: str, b: str) -> float:
    """How much it says that `a` (written) was heard as `b`: little for "a", 1 for a long word, 0 for another word."""
    if not a or not b:
        return 0.0
    worth = 1.0 if len(a) > 5 else 0.4 + 0.12 * len(a)
    if a == b:
        return worth
    if min(len(a), len(b)) < 4:
        return 0.0
    ratio = difflib.SequenceMatcher(None, a, b, autojunk=False).ratio()
    return worth * ratio * 0.8 if ratio >= 0.65 else 0.0


def _pairs(written: list[str], heard: list[str]) -> list[tuple[int, int]]:
    """Which written word was heard as which, both in order: the pairs that make the most sense together. Words
    heard one after the other as they're written count for more, so a stray "the" is no match."""
    import numpy as np

    n, m = len(written), len(heard)
    known: dict[tuple[str, str], float] = {}
    best = np.zeros((n + 1, m + 1))  # the best up to here
    ends = np.full((n + 1, m + 1), -1.0)  # ...ending with this pair
    for i, a in enumerate(written):
        row = np.array([known.setdefault((a, b), _alike(a, b)) if (a, b) not in known else known[(a, b)] for b in heard])
        pair = np.where(row > 0, row + np.maximum(best[i, :m] - 0.3, np.where(ends[i, :m] > 0, ends[i, :m] + 0.3, -1.0)), -1.0)
        ends[i + 1, 1:] = pair
        best[i + 1, 1:] = np.maximum.accumulate(np.maximum(best[i, 1:], pair))
    out, i, j = [], n, m
    while i and j:
        if best[i, j] == best[i - 1, j]:
            i -= 1
        elif best[i, j] == best[i, j - 1]:
            j -= 1
        else:  # a pair; the ones before it as long as they were heard together
            while True:
                out.append((i - 1, j - 1))
                together = ends[i - 1, j - 1] > 0 and ends[i - 1, j - 1] + 0.3 >= best[i - 1, j - 1] - 0.3
                i, j = i - 1, j - 1
                if not together:
                    break
    return out[::-1]


def _surely(written: list[str], heard: list[tuple[float, str]]) -> list[tuple[int, float]]:
    """(which written word, when it was heard), leaving out pairs on their own: with none near them both in the text
    and in time, they're chance."""
    at = [(i, heard[j][0]) for i, j in _pairs(written, [w for _, w in heard])]
    return [(i, t) for i, t in at if any(k != i and abs(k - i) <= 5 and abs(u - t) <= 1.0 + 1.5 * abs(k - i) for k, u in at)]


def matched(lines: list[Line], heard: list[tuple[float, str]], notes: list[dict], duration: float, count) -> list[dict] | None:
    """The words of plain lyrics at the times they were heard, [(time, word), ...]; the ones that weren't heard as
    written go between those, over the notes there. None when too little of the text was heard to go by."""
    flat = [(w, i) for i, line in enumerate(lines) for w in line.words]
    heard = [(t, _plain(w)) for t, w in heard if _plain(w)]
    if len(flat) < 2 or len(heard) < 2:
        return None
    written = [_plain(w) for w, _ in flat]
    at = _surely(written, heard)
    if len(at) < max(2, 0.15 * len(flat)):
        return None
    if len(at) < CLEARLY * len(flat):
        # The same words heard in the opposite order can only match by chance: that many pairs say nothing.
        by_chance = len(_surely(written, [(t, w) for (t, _), (_, w) in zip(heard, reversed(heard))]))
        if len(at) < BY_CHANCE * by_chance:
            return None
    out: list[dict] = []
    starts = [n["t"] for n in notes]

    def its_note(t: float) -> float:
        """The start of the note a word heard at `t` is sung on, or `t`."""
        k = bisect.bisect_left(starts, t)
        near = min(starts[max(0, k - 1):k + 1], key=lambda s: abs(s - t), default=t)
        return near if abs(near - t) <= NEAR else t

    def between(first: int, last: int, start: float, end: float, was_heard: bool = False) -> None:
        """`was_heard`: the first of them was, at `start`: it stays there, and the others go over the notes after its own."""
        words = [w for w, _ in flat[first:last]]
        others = [t for t, _ in heard if start - 0.02 <= t < end - 0.02]
        if len(others) == len(words):  # as many as were heard, if as something else: those are their times
            out.extend({"t": round(t, 3), "d": 1.5, "text": w, "line": line} for t, (w, line) in zip(others, flat[first:last]))
            return
        begin = its_note(start) if was_heard else start
        inside = [n for n in notes if begin - 0.02 <= n["t"] < min(end - 0.05, its_note(end) - 0.02)]
        spread = _spread(words, inside if len(inside) >= len(words) / 2 else [], start, end, 0, count)
        if was_heard:
            spread[0]["t"] = round(start, 3)
        for word, (_, line) in zip(spread, flat[first:last]):
            out.append({**word, "line": line})

    def sung(first: int, last: int, start: float, end: float) -> bool:
        """Whether the notes there are about as many as these words need: then they're sung on all of those."""
        there = bisect.bisect_left(starts, end - 0.05) - bisect.bisect_left(starts, start - 0.02)
        return (last - first) / 2 <= there <= 2.5 * sum(count(w) for w, _ in flat[first:last])

    def room(words: list[tuple[str, int]]) -> float:  # about how long these take to sing
        return 0.3 * sum(count(w) for w, _ in words) + 0.2

    first, t = at[0]
    if first:
        between(0, first, 0.0 if sung(0, first, 0.0, t) else max(0.0, t - room(flat[:first])), t)
    for k, (i, t) in enumerate(at):
        if k + 1 < len(at):
            last, end = at[k + 1]
        else:
            last, end = len(flat), min(duration or 1e9, t + room(flat[i:]))
            over = notes[-1]["t"] + notes[-1]["d"] if notes else 0.0
            if last > i + 1 and over > end and sung(i, last, t, over):
                end = over
        if end - t > room(flat[i:last]) + 1.0 and last < len(flat) and not (last > i + 1 and sung(i, last, t, end)):  # a break: its line ends before it, the next begins after
            turn = next((j for j in range(i + 1, last) if flat[j][1] != flat[j - 1][1]), last)
            between(i, turn, t, t + room(flat[i:turn]), True)
            if turn < last:
                between(turn, last, end - room(flat[turn:last]), end)
        else:
            between(i, last, t, end, True)
    return _in_order(out)


def _in_order(words: list[dict], longest: float = 1.5) -> list[dict]:
    """Each word after the one before it, which ends by then."""
    for a, b in zip(words, words[1:]):
        b["t"] = round(max(b["t"], a["t"] + 0.02), 3)
        a["d"] = round(max(0.02, min(a["d"], b["t"] - a["t"], longest)), 3)
    return words


def corrected(lines: list[Line], before: list[dict]) -> list[dict] | None:
    """The words of `lines` with the times of the same words in `before`, which came with exact ones; changed words get
    the time of those they replace. None when it's another text."""
    flat = [(w, i) for i, line in enumerate(lines) for w in line.words]
    before = sorted(before, key=lambda w: w["t"])
    same = difflib.SequenceMatcher(None, [_plain(w["text"]) for w in before], [_plain(w) for w, _ in flat], autojunk=False)
    if not flat or not before or same.ratio() < 0.5:
        return None
    out: list[dict] = []
    for _, a0, a1, b0, b1 in same.get_opcodes():
        if a1 - a0 == b1 - b0:
            times = [(w["t"], w["d"]) for w in before[a0:a1]]
        elif b1 > b0:
            n = b1 - b0
            if a1 > a0:
                start, end = before[a0]["t"], before[a1 - 1]["t"] + before[a1 - 1]["d"]
                step = (end - start) / n
            elif a0:  # new words: they share the time from the word before them to the one after
                start = before[a0 - 1]["t"]
                step = min(UNTIMED_WORD, (before[a0]["t"] - start) / (n + 1) if a0 < len(before) else UNTIMED_WORD)
                start += step
            else:
                step = min(UNTIMED_WORD, before[0]["t"] / n)
                start = before[0]["t"] - step * n
            times = [(start + step * k, step) for k in range(n)]
        else:
            continue
        out += [{"t": round(t, 3), "d": round(d, 3), "text": w, "line": i} for (t, d), (w, i) in zip(times, flat[b0:b1])]
    return _in_order(out, 60.0)


def align(lines: list[Line], notes: list[dict], duration: float, heard: list[tuple[float, str]] = ()) -> list[dict]:
    """Each word with a time: [{"t", "d", "text", "line"}], `line` numbering the lyric lines. `heard`: the words the
    model heard in the vocals, for lyrics without times."""
    if not lines:
        return []
    notes = sorted(notes, key=lambda n: n["t"])
    words: list[dict] = []
    everything = "\n".join(line.text for line in lines)
    english, japanese = texts.is_english(everything), bool(texts.KANA.search(everything))

    def count(word: str) -> int:
        return texts.syllables(word, english, japanese)

    if all(line.t is not None for line in lines):
        for i, line in enumerate(lines):
            start = line.t
            end = lines[i + 1].t if i + 1 < len(lines) else (notes[-1]["t"] + notes[-1]["d"] if notes else start + 4.0)
            end = max(end, start + 0.3)
            if any(t is not None for t in line.word_times):  # enhanced LRC: words already timed
                for w, t in zip(line.words, _filled(line.word_times, start, end, line.end)):
                    words.append({"t": round(t, 3), "d": 0.0, "text": w, "line": i})
                continue
            inside = [n for n in notes if start - 0.15 <= n["t"] < end - 0.05]
            words.extend(_spread(line.words, inside, start, end, i, count))
        for a, b in zip(words, words[1:]):
            if a["d"] <= 0.0:
                a["d"] = round(max(0.1, min(1.5, b["t"] - a["t"])), 3)
        if words and words[-1]["d"] <= 0.0:
            words[-1]["d"] = 0.5
        return words
    if heard:
        found = matched(lines, list(heard), notes, duration, count)
        if found:
            return found
    # Plain text: lines onto sung phrases when the counts allow, else all words over all notes.
    phrases = _phrases(notes)
    if phrases and len(phrases) == len(lines):
        for i, (line, phrase) in enumerate(zip(lines, phrases)):
            words.extend(_spread(line.words, phrase, phrase[0]["t"], phrase[-1]["t"] + phrase[-1]["d"], i, count))
        return words
    flat = [(w, i) for i, line in enumerate(lines) for w in line.words]
    if not notes:
        return []  # nothing to hang untimed words on
    spread = _spread([w for w, _ in flat], notes, notes[0]["t"], duration, 0, count)
    for word, (_, i) in zip(spread, flat):
        word["line"] = i
    return spread


def _install_av_shim() -> None:
    """faster-whisper imports PyAV to open files, which it never does here: it's given the samples.
    PyAV's wheels carry GPL libraries (x264, x265), so a shipped analyser leaves it out."""
    import sys
    import types

    try:
        import av  # noqa: F401
    except ImportError:
        sys.modules["av"] = types.ModuleType("av")


def transcriber_available() -> bool:
    try:
        _install_av_shim()
        import faster_whisper  # noqa: F401
        return True
    except ImportError:
        return False


def transcribe(vocals, sr: int) -> list[Line]:
    """Lyrics heard in the vocals, with word times (optional: needs faster-whisper, MIT)."""
    import numpy as np
    from faster_whisper import WhisperModel
    import librosa

    audio = librosa.resample(np.asarray(vocals, dtype=np.float32), orig_sr=sr, target_sr=16000)
    model = WhisperModel("small", device="cpu", compute_type="int8")
    # Which language it is goes by the first half minute of singing or, when that isn't clear, by up to four.
    segments, _ = model.transcribe(audio, word_timestamps=True, vad_filter=True, language_detection_segments=4)
    lines = []
    for seg in segments:
        ws = [w for w in (seg.words or []) if w.word.strip()]
        if ws:
            parts, times = [], []
            for w in ws:  # (it may hear two characters as one word: they share its time between them)
                found = texts.words(w.word)
                parts += found
                step = (float(w.end) - float(w.start)) / max(1, len(found))
                times += [float(w.start) + k * step for k in range(len(found))]
            lines.append(Line(texts.join(parts), float(seg.start), times, parts))
    return lines


def words_heard(lines: list[Line]) -> list[list]:
    """What `transcribe` heard as [[time, word], ...], kept in the chart to line other lyrics up with."""
    return [[round(t, 2), w] for line in lines for w, t in zip(line.words, line.word_times) if t is not None]


def syllables_said(heard: list[list], lines: list[tuple[float | None, list[str]]]) -> int:
    """How many syllables are heard in a song's vocals: those of the words heard or, if it's more (nobody listened, or
    the model made out little of them), about as many as would be heard of all its words. `lines`: (when, its words); of
    several at the same moment only the first is sung, the others are its translations."""
    words, before = [], None
    for t, line in lines:
        if t is None or t != before:
            words += line
        before = t

    def count(said: list[str]) -> int:
        text = " ".join(said)
        english, japanese = texts.is_english(text), bool(texts.KANA.search(text))
        return sum(texts.syllables(word, english, japanese) for word in said)

    return max(count([w for _, w in heard]), round(count(words) * HEARS))


def is_timed(track: dict) -> bool:
    """Whether a song's lyrics came with times, which nothing the analyser finds out is as good as."""
    return bool(track.get("lyricsTimed")) or track.get("lyricsSource") in TIMED


def heard_in(folder: Path, track: dict) -> list[list]:
    """The words heard in an analysed song's vocals: kept from its import, else listened for now, if that's possible."""
    if track.get("heard"):
        return track["heard"]
    if track.get("lyricsSource") == HEARD and track.get("lyrics"):  # imported before they were kept: its lyrics are what was heard
        return [[w["t"], w["text"]] for w in track.get("lyrics", [])]
    stem = next(iter(sorted(folder.glob("stems/vocals.*"))), None)
    if stem is None or not transcriber_available():
        return []
    try:
        from .decode import load_audio
        return words_heard(transcribe(load_audio(stem, 16000).mean(axis=0), 16000))
    except Exception as problem:  # whatever it is, they can still be spread over the notes
        print(f"warning: the vocals couldn't be listened to: {type(problem).__name__}: {problem}", file=sys.stderr)
        return []


def attach(folder: str | Path, text: str, source: str = "provided") -> dict:
    """Give an analysed song lyrics (or new ones): lined up with its vocals and saved
    in its chart. Returns {"words", "lines", "notes", "times"}, the last saying where the words' times are from: "given",
    "heard", or "spread" evenly over the singing."""
    import json

    folder = Path(folder)
    chart_path = folder / "chart.json"

    def now() -> tuple[dict, dict]:
        chart = json.loads(chart_path.read_text(encoding="utf-8"))
        return chart, chart.setdefault("tracks", {}).get("vocals") or {"instrument": "vocals", "source": "lyrics only", "notes": []}

    chart, track = now()
    lines = parse(text)
    given = bool(lines) and all(line.t is not None for line in lines)
    words = None if given or not is_timed(track) else corrected(lines, track.get("lyrics", []))
    heard = track.get("heard", [])
    if lines and not given and not words:
        heard = heard_in(folder, track)
        chart, track = now()  # (listening takes a minute or more: the chart can have been changed meanwhile)
    times = "given"
    if not words:
        notes = track.get("notes", []) + track.get("spoken", [])  # sung notes and rapped syllables
        duration = float(chart["song"].get("durationSec", 0.0))
        words = align(lines, notes, duration, heard)
        if not given:
            times = "heard" if heard and words != align(lines, notes, duration) else "spread"
    notes = track.get("notes", []) + track.get("spoken", [])
    if not words and not notes:
        raise ValueError("These lyrics have no times, and the song has no vocals to line them up with "
                         "(it needs stem separation, or lyrics in .lrc form with times).")
    track["lyrics"] = words
    track["lyricsSource"] = source
    track.pop("lyricsTimed", None)
    if words and times == "given":
        track["lyricsTimed"] = True
    if heard:
        track["heard"] = heard
    chart["tracks"]["vocals"] = track
    write_json(chart_path, chart)
    return {"words": len(words), "lines": len(lines), "notes": len(track.get("notes", [])),
            "times": times if words else ""}
