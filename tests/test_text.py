"""Lyrics, tags and file names in any alphabet."""
import json

import pytest

from riffline.engine import lyrics, text

SAID = {
    "ru": ("Солнце встаёт над городом\nи тихо поёт река\nмы идём навстречу утру", ["cp1251", "koi8-r", "utf-16"]),
    "ja": ("夜明けの空に光がさして\n静かな街が目を覚ます", ["cp932", "euc-jp", "utf-16"]),
    "ko": ("새벽 하늘에 빛이 내려와\n조용한 거리가 깨어나", ["cp949"]),
    "zh": ("黎明的光照在我的身上\n安静的城市慢慢醒来", ["gb18030"]),
    "tw": ("黎明的光照在我的身上\n安靜的城市慢慢醒來", ["big5"]),
    "es": ("El sol se levantará mañana\nsobre la ciudad dormida\n¿dónde estás, corazón?", ["cp1252", "utf-16"]),
    "fr": ("Le soleil se lève sur la ville\nça commence à chanter, même là-bas", ["cp1252"]),
    "de": ("Die Sonne geht über der Stadt auf\nund weiß nicht, dass ich höre", ["cp1252"]),
    "pl": ("Żółta łódka płynie w świt\ncicho śpiewa rzeka", ["cp1250"]),
    "cs": ("Nad městem vychází slunce\nřeka tiše zpívá", ["cp1250"]),
    "hu": ("Felkel a nap a város fölött\nhűvös szél fúj, őszi dal szól", ["cp1250"]),
    "ro": ("Răsare soarele peste oraş\nşi râul cântă în şoaptă", ["cp1250"]),
    "pt": ("O sol nasce sobre a cidade\nnão há ninguém na canção da manhã", ["cp1252"]),
    "sv": ("Solen går upp över staden\noch ån sjunger så tyst", ["cp1252"]),
    "tr": ("Güneş doğuyor şehrin üstüne\nırmak şarkı söylüyor", ["cp1254"]),
    "el": ("ο ήλιος βγαίνει σιγά σιγά\nπάνω από την πόλη", ["cp1253"]),
    "he": ("אור הבוקר עולה על העיר\nוהנהר שר בשקט", ["cp1255"]),
    "ar": ("يا نور الصباح تعال إلينا\nالمدينة نائمة", ["cp1256"]),
    "th": ("แสงแรกของวันใหม่\nเมืองค่อยตื่น", ["cp874"]),
}


@pytest.mark.parametrize("said, encoding", [(t, e) for t, es in SAID.values() for e in [*es, "utf-8", "utf-8-sig", "utf-16-le"]])
def test_files_saved_by_any_program(said, encoding, tmp_path):
    (tmp_path / "song.lrc").write_bytes(said.encode(encoding))
    assert text.read(tmp_path / "song.lrc") == said


def test_garbled_tags_are_mended():
    """Old taggers wrote another alphabet's bytes as if they were Western European."""
    for said, encoding in (("Рассветная песня", "cp1251"), ("夜明けの歌", "cp932"), ("Η αυγή έρχεται", "cp1253")):
        assert text.mend(said.encode(encoding).decode("latin-1")) == said
    for fine in ("Beyoncé", "Sigur Rós – Ágætis byrjun", "Motörhead", "Ñandú", "夜明けの歌", "Солнце", "Öä", "naïve café", "", "ÀÉÎ"):
        assert text.mend(fine) == fine


def test_words_without_spaces():
    assert text.words("きょう、空が「青い」ね") == ["きょ", "う、", "空", "が", "「青", "い」", "ね"]
    assert text.words("夜明けの空に　光が Shine on!") == ["夜", "明", "け", "の", "空", "に\u3000", "光", "が", "Shine", "on!"]
    assert text.words("새벽 하늘에") == ["새벽", "하늘에"] and text.words("солнце встаёт") == ["солнце", "встаёт"]
    for line in ("きょう、空が「青い」ね", "夜明けの空に　光が Shine on!", "黎明的光，照在我身上", "don't stop now", "сол-нце вста-ёт"):
        assert text.join(text.words(line)) == line


def test_syllables_in_other_languages():
    def count(line, **how):
        return [text.syllables(w, **how) for w in text.words(line)]

    assert count("солнце встаёт над городом", silent_e=False) == [2, 2, 1, 3]
    assert count("żółta łódka", silent_e=False) == [2, 2] and count("noche corazón", silent_e=False) == [2, 3]
    assert count("fire beautiful") == [1, 3]
    assert count("ο ήλιος βγαίνει", silent_e=False) == [1, 2, 2] or count("ο ήλιος βγαίνει", silent_e=False) == [1, 3, 2]
    assert count("새벽 하늘에") == [2, 3] and sum(count("きょうの夜", japanese=True)) == 5 and sum(count("黎明的光")) == 4
    assert all(n >= 1 for n in count("यह सुबह की रोशनी แสงแรก أغنية שיר 🎸 42 ..."))
    for line in ("I'm waiting for the sun and you", "one two three four", "fire", "Beyoncé in the café", "la la la, oh you and me, the end of it"):
        assert text.is_english(line), line
    for line in ("El sol se levanta sobre la noche", "non dire che te ne vai", "ich und du", "Żółta łódka płynie"):
        assert not text.is_english(line), line


def test_timed_words_in_pieces_stay_in_order():
    """A timed Japanese word is split into its characters; those between two times are spread between them."""
    lines = lyrics.parse_lrc("[00:10.00]<00:12.00>夜明けの<00:13.50>歌")
    words = lyrics.align(lines, [], 20.0)
    times = [w["t"] for w in words]
    assert [w["text"] for w in words][:1] == ["夜"] and times == sorted(times) and times[0] == 12.0 and times[-1] == 13.5, words


def test_japanese_lyrics_land_on_the_notes():
    """Each character on a note of its own, where the whole line used to be one word."""
    notes = [{"t": 1.0 + i * 0.25, "d": 0.25} for i in range(6)]
    words = lyrics.align(lyrics.parse("そらのひかり"), notes, 5.0)
    assert [w["text"] for w in words] == list("そらのひかり") and [w["t"] for w in words] == [n["t"] for n in notes]
    timed = lyrics.parse("[00:01.00]<00:01.00>夜<00:01.50>明け <00:02.00>の空")
    assert timed[0].words == ["夜", "明", "け\u3000", "の", "空"] and timed[0].word_times == [1.0, 1.5, None, 2.0, None]


def test_names_of_files_without_tags():
    for name, artist, title in (("Avicii - Wake Me Up", "Avicii", "Wake Me Up"), ("03 - The Band – A Song", "The Band", "A Song"),
                                ("暁の楽団 - 夜明けの歌", "暁の楽団", "夜明けの歌"), ("Follow You", "", "Follow You"), ("07. Some Song", "", "Some Song"),
                                ("Wake Me Up - Live", "", "Wake Me Up - Live"), ("Artist - Song - Acoustic Version", "Artist", "Song - Acoustic Version"),
                                ("99 Problems", "", "99 Problems"), ("self-titled", "", "self-titled"), ("my_band_-_my_song", "my band", "my song"),
                                ("22", "", "22"), ("01 - Intro", "", "Intro")):
        assert text.artist_and_title(name) == (artist, title), name
    assert text.artist_and_title("___") == ("", "___") and text.artist_and_title("  ") == ("", "  ")  # (nothing to go by)


def test_the_game_gets_any_alphabet_back(tmp_path):
    """What the analyser says goes to the game as UTF-8, whatever Windows' code page is."""
    import os
    import subprocess
    import sys

    env = {k: v for k, v in os.environ.items() if k not in ("PYTHONIOENCODING", "PYTHONUTF8")}
    file = tmp_path / "песня 夜.lrc"
    file.write_bytes("солнце – ñ".encode("cp1251", errors="ignore"))
    said = subprocess.run([sys.executable, "-m", "riffline", "text", str(file)], capture_output=True, env=env, timeout=60)
    assert json.loads(said.stdout)["text"].startswith("солнце")
    said = subprocess.run([sys.executable, "-m", "riffline", "notes", str(tmp_path / "нет 夜.mid")], capture_output=True, env=env, timeout=60)
    assert "нет 夜.mid" in said.stderr.decode("utf-8")
