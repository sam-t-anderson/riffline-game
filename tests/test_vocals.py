"""Vocals: the sung melody, and lyrics lined up with it."""
import json

import numpy as np
import pytest

from riffline.engine import lyrics, text
from riffline.engine.notes import transcribe_vocals

SR = 22050


def sung(melody, sr=SR, vibrato=0.4):
    """A voice-like tone: each (midi, seconds) with vibrato, a short breath between notes."""
    out = []
    for midi, dur in melody:
        n = int(dur * sr)
        t = np.arange(n) / sr
        hz = 440 * 2 ** ((midi - 69 + vibrato * np.sin(2 * np.pi * 5.5 * t)) / 12)
        phase = 2 * np.pi * np.cumsum(hz) / sr
        env = np.minimum(1, t / 0.03) * np.minimum(1, (dur - t) / 0.03)
        out.append(env * sum(np.sin(h * phase) / h for h in range(1, 6)) * 0.3)
        out.append(np.zeros(int(0.05 * sr)))
    return np.concatenate(out)


def test_transcribe_vocals_follows_the_melody_through_vibrato():
    melody = [(60, 0.6), (62, 0.4), (64, 0.8), (67, 0.5), (64, 0.5), (60, 1.0)]
    notes = transcribe_vocals(sung(melody), SR)
    assert [n.midi for n in notes] == [m for m, _ in melody], [(n.midi, n.t, n.d) for n in notes]
    starts = np.cumsum([0] + [d + 0.05 for _, d in melody[:-1]])
    assert all(abs(n.t - s) < 0.08 for n, s in zip(notes, starts))


def test_lrc_lines_words_and_offset():
    text = "[ar:Someone]\n[offset:+500]\n[00:01.50]Hello there\n[00:04.00]<00:04.00>Bright <00:04.60>morning\n[00:06.00][00:09.00]La la\n"
    lines = lyrics.parse(text)
    assert [line.text for line in lines] == ["Hello there", "Bright morning", "La la", "La la"]
    assert lines[0].t == pytest.approx(1.0) and lines[2].t == pytest.approx(5.5) and lines[3].t == pytest.approx(8.5)
    assert lines[1].word_times == [pytest.approx(3.5), pytest.approx(4.1)]
    again = lyrics.parse("[00:02.00][00:10.00]<00:02.00>La <00:02.50>la")
    assert again[1].word_times == [pytest.approx(10.0), pytest.approx(10.5)]  # a repeat's words move with it


def test_syllables():
    assert [text.syllables(w) for w in ["I", "love", "morning", "beautiful", "fire", "the"]] == [1, 1, 2, 3, 1, 1]


def test_align_timed_lines_put_words_on_notes():
    notes = [{"t": 1.0 + 0.5 * i, "d": 0.4, "midi": 60} for i in range(4)] + [{"t": 4.0 + 0.5 * i, "d": 0.4, "midi": 62} for i in range(3)]
    words = lyrics.align(lyrics.parse("[00:01.00]sing a morning\n[00:04.00]with me now"), notes, 10.0)
    assert [w["text"] for w in words] == ["sing", "a", "morning", "with", "me", "now"]
    assert [w["t"] for w in words[:3]] == [1.0, 1.5, 2.0]  # "morning" takes two notes
    assert words[2]["d"] == pytest.approx(0.9)
    assert [w["line"] for w in words] == [0, 0, 0, 1, 1, 1]
    assert [w["t"] for w in words[3:]] == [4.0, 4.5, 5.0]


def test_align_plain_text_onto_phrases():
    notes = [{"t": 0.5 + 0.4 * i, "d": 0.35, "midi": 60} for i in range(3)] + \
            [{"t": 5.0 + 0.4 * i, "d": 0.35, "midi": 62} for i in range(2)]
    words = lyrics.align(lyrics.parse("Oh my love\nCome home"), notes, 8.0)
    assert [(w["text"], w["t"], w["line"]) for w in words] == [("Oh", 0.5, 0), ("my", 0.9, 0), ("love", 1.3, 0),
                                                              ("Come", 5.0, 1), ("home", 5.4, 1)]


def test_align_without_notes_needs_times():
    assert lyrics.align(lyrics.parse("no times here"), [], 10.0) == []
    timed = lyrics.align(lyrics.parse("[00:02.00]two words"), [], 10.0)
    assert [w["text"] for w in timed] == ["two", "words"] and timed[0]["t"] == 2.0


def test_find_beside_the_audio_and_in_tags(tmp_path):
    audio = tmp_path / "Song.mp3"
    audio.write_bytes(b"")
    assert lyrics.find(audio, {"lyrics": "from tags"}) == ("from tags", "the file's tags")
    (tmp_path / "Song.lrc").write_text("[00:01.00]side file", encoding="utf-8")
    assert lyrics.find(audio, {"lyrics": "from tags"}) == ("[00:01.00]side file", "lrc file")


def test_attach_lyrics_to_a_song(tmp_path):
    chart = {"song": {"durationSec": 10.0}, "tracks": {"vocals": {"instrument": "vocals", "source": "pyin",
             "notes": [{"t": 1.0, "d": 0.5, "midi": 60}, {"t": 2.0, "d": 0.5, "midi": 62}]}}}
    (tmp_path / "chart.json").write_text(json.dumps(chart), encoding="utf-8")
    assert lyrics.attach(tmp_path, "hello you") == {"words": 2, "lines": 1, "notes": 2, "times": "spread"}
    saved = json.loads((tmp_path / "chart.json").read_text(encoding="utf-8"))
    assert [w["text"] for w in saved["tracks"]["vocals"]["lyrics"]] == ["hello", "you"]
    assert saved["tracks"]["vocals"]["lyricsSource"] == "provided"
    (tmp_path / "chart.json").write_text(json.dumps({"song": {"durationSec": 5.0}, "tracks": {}}), encoding="utf-8")
    with pytest.raises(ValueError):
        lyrics.attach(tmp_path, "plain words, no notes")


def test_double_time_is_halved():
    from riffline.engine.pipeline import halve_double_time

    beats = np.arange(0, 30, 0.24)  # 250 BPM: eighth notes of a 125 BPM song
    downbeats = beats[1::8]  # bars start on the odd beats
    kept, downs = halve_double_time(beats, downbeats)
    assert 60 / np.median(np.diff(kept)) == pytest.approx(125, rel=0.01)
    assert np.allclose(kept[:3], beats[1:6:2]) and len(downs) == len(downbeats)
    normal = np.arange(0, 30, 0.5)
    assert halve_double_time(normal, normal[::4])[0] is not None and len(halve_double_time(normal, normal[::4])[0]) == len(normal)


def _verse() -> tuple[list[tuple[float, str]], str]:
    """A made-up verse, sung at two words a second, with a break of 12 s in the middle."""
    text = ("walking down the empty street tonight\nevery window has a yellow light\nnobody remembers what we said\n"
            "all the letters waiting to be read\nmorning comes and paints the houses gold\nthere's a story that was never told\n"
            "carry me across the silver bridge\nto the garden on the other ridge")
    out, t = [], 10.0
    for i, line in enumerate(text.split("\n")):
        t += 12.0 if i == 4 else 0.5
        for word in line.split():
            out.append((round(t, 2), word))
            t += 0.5
    return out, text


def test_plain_lyrics_take_the_times_the_words_were_heard():
    sung, text = _verse()
    notes = [{"t": t, "d": 0.4, "midi": 60} for t, _ in sung]
    # What a model hears: some words wrong, some missed, a few that nobody sang, and none of the fifth line.
    heard = [(t, {"empty": "MT", "yellow": "yello,", "letters": "leaders", "bridge": "Bridge."}.get(w, w))
             for k, (t, w) in enumerate(sung) if k % 7 != 3 and not 24 <= k < 30]
    heard = sorted(heard + [(3.0, "the"), (31.0, "oh"), (60.0, "thank"), (60.4, "you")])
    words = lyrics.align(lyrics.parse(text), notes, 70.0, heard)
    assert [w["text"] for w in words] == [w for _, w in sung]
    off = [abs(w["t"] - t) for w, (t, _) in zip(words, sung)]
    assert max(off) <= 0.6 and sum(o < 0.05 for o in off) > 0.85 * len(off)
    assert [w["line"] for w in words][:7] == [0] * 6 + [1] and words[-1]["line"] == 7
    assert all(a["t"] < b["t"] and a["d"] > 0 for a, b in zip(words, words[1:]))


def test_lyrics_of_another_song_are_not_forced_onto_what_was_heard():
    sung, _ = _verse()
    notes = [{"t": t, "d": 0.4, "midi": 60} for t, _ in sung]
    other = "Zwei kleine Vögel sitzen im Baum\nund singen leise ihren Traum"
    assert lyrics.align(lyrics.parse(other), notes, 70.0, sung) == lyrics.align(lyrics.parse(other), notes, 70.0)


def test_words_that_match_by_chance_are_nothing_to_go_by():
    sung, text = _verse()
    notes = [{"t": t, "d": 0.4, "midi": 60} for t, _ in sung]
    muddled = [(t, w) for (t, _), (_, w) in zip(sung, sung[::-1])]  # the right words, none where it's sung
    assert lyrics.align(lyrics.parse(text), notes, 70.0, muddled) == lyrics.align(lyrics.parse(text), notes, 70.0)


def test_new_lyrics_listen_to_the_songs_vocals(tmp_path, monkeypatch):
    """The stem is stereo and the model takes one channel."""
    import soundfile as sf

    sung, text = _verse()
    (tmp_path / "stems").mkdir()
    sf.write(tmp_path / "stems" / "vocals.wav", np.zeros((44100, 2), dtype=np.float32), 44100)
    (tmp_path / "chart.json").write_text(json.dumps({"song": {"durationSec": 70.0}, "tracks": {"vocals": {
        "instrument": "vocals", "notes": [{"t": t, "d": 0.4, "midi": 60} for t, _ in sung], "lyrics": [], "lyricsSource": "provided"}}}), encoding="utf-8")
    asked = []

    def listen(vocals, sr):
        asked.append((vocals.shape, sr))
        return [lyrics.Line(" ".join(w for _, w in sung), sung[0][0], [t for t, _ in sung], [w for _, w in sung])]

    monkeypatch.setattr(lyrics, "transcriber_available", lambda: True)
    monkeypatch.setattr(lyrics, "transcribe", listen)
    lyrics.attach(tmp_path, text)
    assert asked == [((16000,), 16000)]
    track = json.loads((tmp_path / "chart.json").read_text(encoding="utf-8"))["tracks"]["vocals"]
    assert [w["t"] for w in track["lyrics"]] == pytest.approx([t for t, _ in sung], abs=0.02) and len(track["heard"]) == len(sung)
    lyrics.attach(tmp_path, text)  # what was heard is kept: nobody has to listen again
    assert len(asked) == 1


def test_correcting_heard_lyrics_keeps_their_times(tmp_path):
    import json

    sung, text = _verse()
    heard = [{"t": t, "d": 0.4, "text": "MT" if w == "empty" else w, "line": 0} for t, w in sung]
    chart = {"song": {"durationSec": 70.0}, "tracks": {"vocals": {"notes": [{"t": 1.0, "d": 60.0, "midi": 60}], "lyrics": heard,
                                                                   "lyricsSource": lyrics.HEARD}}}
    (tmp_path / "chart.json").write_text(json.dumps(chart), encoding="utf-8")
    assert lyrics.attach(tmp_path, text)["words"] == len(sung)
    track = json.loads((tmp_path / "chart.json").read_text(encoding="utf-8"))["tracks"]["vocals"]
    assert [(w["t"], w["text"]) for w in track["lyrics"]] == sung and track["lyricsSource"] == "provided"
    lyrics.attach(tmp_path, text.replace("silver", "golden"))  # and once more: what was heard is still known
    again = json.loads((tmp_path / "chart.json").read_text(encoding="utf-8"))["tracks"]["vocals"]["lyrics"]
    assert [w["t"] for w in again] == [t for t, _ in sung] and any(w["text"] == "golden" for w in again)


def test_a_verse_nobody_heard_goes_over_its_notes():
    """...not into the second after the last word that was heard."""
    sung, text = _verse()
    notes = [{"t": t, "d": 0.4, "midi": 60} for t, _ in sung]
    for unheard in (range(24, 38), range(32, len(sung)), range(0, 18)):  # in the middle, at the end, at the start
        heard = [w for k, w in enumerate(sung) if k not in unheard]
        words = lyrics.align(lyrics.parse(text), notes, 70.0, heard)
        off = [abs(w["t"] - t) for w, (t, _) in zip(words, sung)]
        assert sum(o < 0.6 for o in off) > 0.9 * len(off), (unheard, max(off))


def test_a_word_stays_where_it_was_heard():
    """Its note began a little before that: the words after it go over the notes after that one."""
    sung, text = _verse()
    notes = [{"t": t, "d": 0.4, "midi": 60} for t, _ in sung]
    heard = [(round(t + 0.12, 2), w) for k, (t, w) in enumerate(sung) if k % 4 != 2]
    words = lyrics.align(lyrics.parse(text), notes, 70.0, heard)
    late = [w["t"] - t for w, (t, _) in zip(words, sung)]
    assert all(abs(x - 0.12) < 0.03 for k, x in enumerate(late) if k % 4 != 2)
    assert all(abs(x) < 0.15 for k, x in enumerate(late) if k % 4 == 2), [round(x, 2) for x in late]


def test_a_song_of_one_repeated_line_is_recognised():
    line = "dance until the morning"
    heard = [(10.0 + 0.5 * k, line.split()[k % 4]) for k in range(64)]
    notes = [{"t": t, "d": 0.4, "midi": 60} for t, _ in heard]
    words = lyrics.align(lyrics.parse("\n".join([line] * 16)), notes + [{"t": 100.0, "d": 1.0, "midi": 60}], 110.0, heard)
    assert max(abs(w["t"] - t) for w, (t, _) in zip(words, heard)) < 0.05


def test_the_last_characters_of_a_timed_line_stay_near_it():
    """The next line comes 20 s later; the lyrics can say when this one ends."""
    text = "[00:10.00]<00:10.00>\u591c<00:10.40>\u660e\u3051\n[00:32.00]<00:32.00>\u6b4c"
    words = lyrics.align(lyrics.parse(text), [], 40.0)
    assert words[2]["t"] - words[1]["t"] < 0.5
    words = lyrics.align(lyrics.parse(text.replace("\u3051\n", "\u3051<00:12.40>\n")), [], 40.0)
    assert words[2]["t"] == pytest.approx(11.4)


def test_headings_are_not_sung():
    assert [line.text for line in lyrics.parse("[Verse 1]\nhello you\n[Chorus]\nla la [softly]")] == ["hello you", "la la [softly]"]
    assert [line.text for line in lyrics.parse("[00:01.00][Intro]\n[00:02.00]hello")] == ["hello"]


def _song(folder, vocals, duration=70.0):
    (folder / "chart.json").write_text(json.dumps({"song": {"durationSec": duration}, "tracks": {"vocals": {
        "instrument": "vocals", **vocals}}}), encoding="utf-8")


def _vocals(folder):
    return json.loads((folder / "chart.json").read_text(encoding="utf-8"))["tracks"]["vocals"]


def test_correcting_a_word_keeps_the_times_lyrics_came_with(tmp_path, monkeypatch):
    sung, text = _verse()
    monkeypatch.setattr(lyrics, "heard_in", lambda *a: pytest.fail("nobody has to listen for that"))
    _song(tmp_path, {"notes": [{"t": 1.0, "d": 60.0, "midi": 60}]})
    timed, k = [], 0
    for line in text.split("\n"):
        words = line.split()
        timed.append("[%02d:%05.2f]" % divmod(sung[k][0], 60) + " ".join("<%02d:%05.2f>%s" % (*divmod(sung[k + i][0], 60), w) for i, w in enumerate(words)))
        k += len(words)
    assert lyrics.attach(tmp_path, "\n".join(timed))["times"] == "given"
    assert [w["t"] for w in _vocals(tmp_path)["lyrics"]] == [t for t, _ in sung] and _vocals(tmp_path)["lyricsTimed"]
    assert lyrics.attach(tmp_path, text.replace("silver", "golden"))["times"] == "given"
    assert [w["t"] for w in _vocals(tmp_path)["lyrics"]] == [t for t, _ in sung]
    lyrics.attach(tmp_path, text.replace("silver", "old and golden"))  # two more words, between their neighbours
    after = _vocals(tmp_path)["lyrics"]
    assert len(after) == len(sung) + 2 and all(a["t"] < b["t"] for a, b in zip(after, after[1:]))
    assert [w["t"] for w in after if w["text"] in ("carry", "bridge", "ridge")] == [t for t, w in sung if w in ("carry", "bridge", "ridge")]


def test_what_changes_while_it_listens_is_kept(tmp_path, monkeypatch):
    sung, text = _verse()
    notes = [{"t": t, "d": 0.4, "midi": 60} for t, _ in sung]
    _song(tmp_path, {"notes": notes})

    def slowly(folder, track):  # the player gives the song another title and takes a note out meanwhile
        chart = json.loads((folder / "chart.json").read_text(encoding="utf-8"))
        chart["song"]["title"] = "Another"
        chart["tracks"]["vocals"]["notes"].pop()
        (folder / "chart.json").write_text(json.dumps(chart), encoding="utf-8")
        return [list(w) for w in sung]

    monkeypatch.setattr(lyrics, "heard_in", slowly)
    assert lyrics.attach(tmp_path, text)["times"] == "heard"
    chart = json.loads((tmp_path / "chart.json").read_text(encoding="utf-8"))
    assert chart["song"]["title"] == "Another" and len(chart["tracks"]["vocals"]["notes"]) == len(notes) - 1
    assert len(chart["tracks"]["vocals"]["lyrics"]) == len(sung)


def test_a_song_nothing_was_heard_in_is_listened_to_again(tmp_path, monkeypatch):
    """The model may have failed at its import."""
    asked = []
    (tmp_path / "stems").mkdir()
    (tmp_path / "stems" / "vocals.wav").write_bytes(b"")
    monkeypatch.setattr(lyrics, "transcriber_available", lambda: asked.append(1) or False)
    assert lyrics.heard_in(tmp_path, {"lyricsSource": lyrics.HEARD, "lyrics": []}) == [] and asked


def test_a_long_word_stays_long_when_another_is_corrected():
    before = [{"t": 1.0, "d": 3.0, "text": "gone", "line": 0}, {"t": 4.5, "d": 0.5, "text": "agian", "line": 0}]
    after = lyrics.corrected(lyrics.parse("gone again"), before)
    assert [(w["t"], w["d"], w["text"]) for w in after] == [(1.0, 3.0, "gone"), (4.5, 0.5, "again")]
