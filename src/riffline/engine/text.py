"""Words in any alphabet: files saved in old encodings, garbled tags, words that aren't parted by spaces, and how
many syllables a word has (which decides how many notes it gets)."""
from __future__ import annotations

import locale
import re
import unicodedata
from pathlib import Path

# Letters beyond a-z that each language uses, by the code page its older files are in.
LATIN = [("cp1252", "áéíóúñü¿¡ªº"), ("cp1252", "àâæçéèêëîïôœùûüÿ"), ("cp1252", "äöüß"), ("cp1252", "ãõáâàçéêíóôúü"),
         ("cp1252", "àèéìíîòóùú"), ("cp1252", "åäöæøéüð"), ("cp1250", "ąćęłńóśźż"), ("cp1250", "áčďéěíňóřšťúůýžäôľĺŕ"),
         ("cp1250", "áéíóöőúüű"), ("cp1250", "ăâîşţ"), ("cp1250", "čćđšž"), ("cp1254", "çğıöşüiâî")]
# The same for other alphabets with a byte a letter: their letters, the most common first.
OTHERS = [("cp1251", "оеаинтслвркмдпуяыьгзбчйхжшюцщэфъёіїєґў"), ("koi8-r", "оеаинтслвркмдпуяыьгзбчйхжшюцщэфъё"),
          ("cp1253", "αοιετσνηυρπκμλςωίόάέγδήύχθώφβξζψϊϋΐΰ"), ("cp1255", "יוהלאראתשמבנדםכחעקפןגטצזסךףץ" + "".join(map(chr, range(0x5b0, 0x5c3)))),
          ("cp1256", "ايلنرومتبدعسفهكةحقجأشصضخطىذئغزثءظآإؤ" + "".join(map(chr, range(0x64b, 0x653)))),
          ("cp874", "านรอ่กเ้งมยลัวดิีทสตะปบคหแจ็พชืขใูุไโผธซ์ภฟฉถึณฐำฮฝญศษฎฏฑฒฌฆฬฤๆฯ๋๊")]
# The everyday characters of Chinese, in either script.
EVERYDAY = set("的一是不了人我在有他这中大来上个国到说们为子和你地出道也时年得就那要下以生会自着去之过家学对可她里后小么心多天而能好都然没日于起还发"
               "成事只作当想看文无开手十用主行方又如前所本见经头面公同三已老从动两长知己把明光夜爱風风雨花梦夢歌山水月星海春秋冬夏红白黑"
               "這來個國說們為時會著過學對裡後麼沒於還發當無開見經頭從動兩長愛紅身照城市慢安静靜忘記记今")
MARKS = "«»‹›„“”‚‘’–—…•·©®°´`¨\xa0"  # in all of these code pages, and no sign of a language
NO_SPACES = r"\u3040-\u30ff\u31f0-\u31ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\U00020000-\U0003ffff\u3005\u3007"  # kana, ideographs
OPENING = "「『（〈《【〔“‘([{¿¡"
# One of them, with what hangs on it: small kana, the long mark, closing punctuation and a wide space.
CHARACTER = re.compile(rf"[{OPENING}]*[{NO_SPACES}][ぁぃぅぇぉゃゅょゎァィゥェォャュョヮー々゛゜\u3099\u309a、。！？…‥・」』）〉》】〕”’,.!?)\]}}～〜　]*")
IDEOGRAPH = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\U00020000-\U0003ffff]")
KANA = re.compile(r"[\u3040-\u30ff]")
VOWELS = {"latin": "aeiouyæøœı", "cyrillic": "аеёиоуыэюяіїєў", "greek": "αεηιουω"}


# ---- old files ------------------------------------------------------------------------------------------

def read(path: str | Path) -> str:
    """A text file as text, whatever program saved it."""
    return decode(Path(path).read_bytes())


def decode(data: bytes) -> str:
    return data.decode(encoding_of(data), errors="replace").removeprefix("\ufeff")


def encoding_of(data: bytes) -> str:
    """What a text is in: UTF-8 or UTF-16, else the old code page that makes the most sense of it."""
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        return "utf-16"
    if 0 in data:  # UTF-16 without its mark: every other byte of a space or a line end is 0
        return "utf-16-le" if data[1::2].count(0) >= data[::2].count(0) else "utf-16-be"
    if _reads(data, "utf-8"):
        return "utf-8"
    return _old(data) or "cp1252"


def _try(data: bytes, encoding: str) -> str:
    try:
        return data.decode(encoding)
    except (UnicodeDecodeError, LookupError):
        return ""


def _reads(data: bytes, encoding: str) -> bool:
    return not data or bool(_try(data, encoding))


def _wide(text: str) -> list[str]:
    return [c for c in text if ord(c) > 0x7f]


def _old(data: bytes) -> str:
    high = sum(b >= 0x80 for b in data)
    for encoding in ("cp932", "euc_jp"):  # Japanese: a good part of it is hiragana
        text = _try(data, encoding)
        wide = _wide(text)
        if wide and sum("\u3040" <= c <= "\u309f" for c in wide) > 0.2 * len(wide) and not re.search("[\uff61-\uff9f\ue000-\uf8ff]", text):
            return encoding
    wide = _wide(_try(data, "cp949"))
    if len(wide) > 2 and sum("\uac00" <= c <= "\ud7a3" and bool(c.encode("euc-kr", "ignore")) for c in wide) > 0.85 * len(wide):
        return "cp949"  # Korean, in its usual syllables (an accent and a letter after it can look like a rare one)
    share, encoding = max((sum(c in EVERYDAY for c in wide) / max(1, len(wide)), e) for e in ("gb18030", "big5") for wide in [_wide(_try(data, e))])
    if share > 0.25 and high >= 4:
        return encoding  # Chinese
    if high > 0.6 * (high + sum(chr(b).isalpha() for b in data if b < 0x80)):  # hardly any a-z: not a Latin alphabet
        sense, encoding = max((_sense(_try(data, e), own), e) for e, own in OTHERS)
        return encoding if sense > 0.45 else _guess(data)
    # A Latin alphabet with accents: the code page where all of them belong to one language, this PC's if in doubt.
    best, fits = "", 0.0
    here = locale.getpreferredencoding(False).lower().replace("-", "")
    for encoding, own in sorted(LATIN, key=lambda pair: pair[0] != here):
        text = _try(data, encoding)
        odd = [c.lower() for c in _wide(text) if c not in MARKS]
        share = sum(c in own for c in odd) / len(odd) if odd else 0.5
        if text and share > fits + 1e-9:
            best, fits = encoding, share
    return best if fits >= 0.5 else _guess(data)


def _sense(text: str, own: str) -> float:
    """How much a text looks like a language with these letters, commonest first: about 0.7 when it is."""
    odd = [c for c in text if ord(c) > 0x7f and c not in MARKS]
    if not odd:
        return 0.0
    each = sum(1.0 - own.index(c.lower()) / len(own) if c.lower() in own else -1.5 for c in odd) / len(odd)
    inside = sum(a.islower() and b.isupper() for a, b in zip(text, text[1:]))  # tHIS wAY ROUND it's another code page
    return each - 2.0 * inside / len(odd) - (0.1 if len(odd) > 1 and all(c.isupper() for c in odd) else 0.0)


def _guess(data: bytes) -> str:
    try:
        from charset_normalizer import from_bytes  # (comes with librosa)
    except ImportError:
        here = locale.getpreferredencoding(False)
        return here if _reads(data, here) else ""
    found = from_bytes(data).best()
    return found.encoding if found else ""


def mend(text: str) -> str:
    """A title or lyrics out of a music file's tags. Old programs put other alphabets there as if they were
    Western European, which reads like "Ñîëíöå"; names that just have an accent or two are left alone."""
    letters = [c for c in text if c.isalpha() or ord(c) > 0x7f]
    high = [c for c in letters if ord(c) > 0x7f]
    if len(high) < 4 or len(high) < 0.6 * len(letters):
        return text
    for encoding in ("latin-1", "cp1252"):
        try:
            data = text.encode(encoding)
        except UnicodeEncodeError:
            continue
        better = _try(data, _old(data) or "ascii")
        if better and not any(unicodedata.category(c) in ("Cc", "Co", "Cn") and c not in "\r\n\t" for c in better) \
                and sum(ord(c) > 0xff for c in better) * 2 > len(better.split()) and "\ufffd" not in better:
            return better
    return text


# ---- words ------------------------------------------------------------------------------------------------

def words(line: str) -> list[str]:
    """The words of a line. Japanese and Chinese aren't written with spaces, so there each character is one, with
    its small kana and punctuation; a space between two of them stays, as the wide one they're written with."""
    out: list[str] = []
    for chunk in line.replace("\u3000", " ").split():
        pieces = _pieces(chunk)
        if out and pieces and _no_space(out[-1][-1]) and _no_space(pieces[0][0]):
            out[-1] += "\u3000"
        out.extend(pieces)
    return out


def _pieces(chunk: str) -> list[str]:
    out, at = [], 0
    for m in CHARACTER.finditer(chunk):
        if m.start() > at:
            out.append(chunk[at:m.start()])
        out.append(m.group())
        at = m.end()
    if at < len(chunk):
        out.append(chunk[at:])
    return out


def _no_space(c: str) -> bool:
    return bool(CHARACTER.fullmatch(c)) or "\u3000" <= c <= "\u303f" or "\uff00" <= c <= "\uff60"


def join(parts: list[str]) -> str:
    """The words of a line as it's written: `words` the other way round."""
    out = ""
    for w in parts:
        if out and not (_no_space(out[-1]) and _no_space(w[0])):
            out += " "
        out += w
    return out


ENGLISH = set("the and you to my of it me your we is that i'm for with she her his they are was what".split())
NOT_ENGLISH = set("el la los las que de y en un una por mi tu te se lo il che di per non e o um uma com eu ich und der die das nicht ein du"
                  " le les des et je ne pas est dans ik het een och jag det som na se ja nie w z si jak".split())


def is_english(text: str) -> bool:
    """Whether a final e is silent. Yes, unless letters with accents or the little words say it's something else."""
    if len(re.findall("[^\x00-\x7f‘’“”–—…é]", text)) > 2:
        return False
    found = re.findall(r"[a-z']+", text.lower())
    return sum(w in ENGLISH for w in found) >= sum(w in NOT_ENGLISH for w in found)


def syllables(word: str, silent_e: bool = True, japanese: bool = False) -> int:
    """About how many syllables a word has, at least 1. `silent_e`: English. `japanese`: an ideograph there is
    mostly two, in Chinese always one."""
    ideographs = len(IDEOGRAPH.findall(word))
    if ideographs or KANA.search(word):
        small = len(re.findall("[ぁぃぅぇぉゃゅょゎァィゥェォャュョヮ\u3099\u309a]", word))
        return max(1, len(KANA.findall(word)) - small + ideographs * (2 if japanese else 1))
    w = word.lower()
    hangul = sum("\uac00" <= c <= "\ud7a3" for c in w)
    if hangul:
        return hangul  # a block is a syllable
    plain = "".join(c for c in unicodedata.normalize("NFD", w) if c.isalpha() or unicodedata.category(c) in ("Mc", "Mn"))
    script = _script(plain)
    if script in VOWELS:
        bare = "".join(c for c in plain if c.isalpha())
        if script == "cyrillic":  # each vowel is one (й and ў are no vowels; NFD took them apart)
            return max(1, sum(c in VOWELS[script] for c in re.sub("[йў]", "", w)))
        if script == "greek":
            return max(1, len(re.findall("αι|ει|οι|υι|ου|αυ|ευ|[αεηιουω]", bare)))
        n = len(re.findall(f"[{VOWELS['latin']}]+", bare))
        if silent_e and bare.endswith("e") and not bare.endswith(("le", "ee", "ye")) and n > 1:
            n -= 1
        return max(1, n)
    if script == "indic":  # every consonant has a vowel unless a sign takes it away
        return max(1, sum(c.isalpha() for c in plain) - 2 * len(re.findall("[\u094d\u09cd\u0a4d\u0acd\u0bcd\u0c4d\u0ccd\u0d4d]", plain)))
    # Hebrew, Arabic, Thai and others write down only some of their vowels.
    return max(1, round(sum(c.isalpha() for c in plain) / 2.2))


def _script(word: str) -> str:
    for c in word:
        if c < "\u0250" and c.isalpha() or "\u1e00" <= c <= "\u1eff":
            return "latin"
        if "\u0370" <= c <= "\u03ff":
            return "greek"
        if "\u0400" <= c <= "\u052f":
            return "cyrillic"
        if "\u0900" <= c <= "\u0d7f":
            return "indic"
    return ""


# ---- names ------------------------------------------------------------------------------------------------

def artist_and_title(name: str) -> tuple[str, str]:
    """A file's name as (artist, title), for files without tags: "03 - Artist - Title" and the like. ("", name)
    when it doesn't say."""
    original = name
    name = re.sub(r"[_\s]+", " ", name).strip() if " " not in name else " ".join(name.split())
    parts = [p.strip() for p in re.split(r"\s+[-–—]\s+", name) if p.strip()]
    if not parts:  # "___", "  ": nothing in it to go by
        return "", original
    if len(parts) > 1 and re.fullmatch(r"\d{1,3}\.?", parts[0]):  # a track number
        parts = parts[1:]
    elif len(parts) == 1 or not re.match(r"\d{1,3}\s", parts[0]):
        parts[0:1] = [re.sub(r"^\d{1,2}\.\s+", "", parts[0])] if parts else []
    version = re.compile(r"\b(live|remix|mix|edit|acoustic|demo|version|remaster\w*|instrumental|karaoke|cover|unplugged)\b", re.I)
    while len(parts) > 2 and version.search(parts[-1]):  # "Artist - Title - Live"
        parts[-2:] = [" - ".join(parts[-2:])]
    if len(parts) < 2 or version.search(parts[1]) and len(parts) == 2 and len(parts[1].split()) < 3:
        return "", " - ".join(parts) or name
    return parts[0], parts[-1]
