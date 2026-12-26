"""Collect the game's texts for translators, and keep the translation files up to date.

    python scripts/translations.py update        # after changing any text: the list of texts and every language
    python scripts/translations.py new fr        # start a language (its two-letter code)
    python scripts/translations.py check         # what's missing or wrong (the tests run this too)

The list is godot/i18n/riffline.pot; a language is godot/i18n/<code>.po, in the format every translation
program opens (Poedit, Weblate...). The game reads them itself (godot/scripts/words.gd), so a translator
can try one by putting it in the game's own folder, user://i18n.

What counts as a text: what's inside tr("..."), tr_n("...", "...", n) and Words.t("..."), and the tables
listed below, whose English is looked up when it's shown.
"""
from __future__ import annotations

import argparse
import ast
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "godot" / "scripts"
FOLDER = ROOT / "godot" / "i18n"
LIST = FOLDER / "riffline.pot"
PROJECT = "Riffline"

# Tables of texts: (file, constant) -> which of its strings: every one, the ones under these keys, or
# the ones in these places of an inner list.
TABLES = {
    ("achievements.gd", "LIST"): {"title", "text"},
    ("credits.gd", "ANALYSER"): (1,), ("credits.gd", "MODELS"): (1,),
    ("draw.gd", "JUDGEMENT"): (0,),
    ("fail_meter.gd", "LEVELS"): {"label"},
    ("harmony.gd", "NAMES"): None,
    ("instruments.gd", "PLAY_AS_LABEL"): None, ("instruments.gd", "DIFFICULTIES"): None, ("instruments.gd", "INPUT_WORD"): None,
    ("instruments.gd", "OWN_INSTRUMENTS"): {"label"}, ("instruments.gd", "DRUM_LANES"): {"label"}, ("instruments.gd", "KIT_PRESETS"): {"label"},
    ("lessons.gd", "TUNE_TEXT"): None,
    ("practice_calendar.gd", "MONTHS"): None,
    ("targets.gd", "TECH_WORD"): None,
    ("instruments.gd", "BUTTON_LANES"): {"label"},
    ("screens/controller_setup.gd", "NAMES"): None, ("screens/controller_setup.gd", "ASK"): None, ("screens/controller_setup.gd", "MOSTLY"): None,
    ("screens/get_songs.gd", "LOOKING"): None,
    ("screens/lessons.gd", "HOW_TO_CONNECT"): None,
    ("screens/library.gd", "SORTS"): (1,), ("screens/library.gd", "SHOWS"): (1,),
    ("screens/play.gd", "SHORTCUTS"): None, ("screens/play.gd", "HINTS"): None,
    ("screens/welcome.gd", "TILES"): (1, 2),
    ("words.gd", "SECTIONS"): None,
}
# Where a lesson's words stand among the arguments of the calls that make it.
LESSON_CALLS = {"lesson": (1, 3), "step": (0, 1), "_two_steps": (0, 1), "song": (1,)}
# Said by the analyser (its steps, where lyrics came from) or made from an id.
ANALYSER_STEPS = [ROOT / "src" / "riffline" / "engine" / name for name in ("pipeline.py", "written.py")]
OTHERS = ["provided", "lrc file", "text file", "the file's tags", "heard in the vocals", "written for the demo",
          "MIDI file", "sheet music", "Guitar Pro tab",
          "Hi Hat", "Hi Hat Open", "Hi Hat Pedal",
          "Burst", "Ripple", "Spiral", "Drip", "Sparkle"]


@dataclass
class Text:
    id: str
    plural: str = ""
    files: list[str] = field(default_factory=list)
    texts: list[str] = field(default_factory=list)
    fuzzy: bool = False
    notes: list[str] = field(default_factory=list)


# ---- reading GDScript --------------------------------------------------------------------------------

def unquote(literal: str) -> str:
    return ast.literal_eval(literal) if "\n" not in literal else literal[1:-1]


def literals(source: str):
    """Each string with what's around it: (start, end, text, calls, argument, dictionary key, constant)."""
    i, n = 0, len(source)
    stack: list[list] = []  # [name or bracket, argument number, last string, current key]
    constant = ""
    while i < n:
        if i == 0 or source[i - 1] == "\n":
            found = re.match(r"(?:static )?(const|func|var|class|signal|extends)\b\s*(\w*)|\tconst (\w+)|(?=[\]})])", source[i:])
            if found and found.group(0):
                constant = found.group(3) or (found.group(2) if found.group(1) == "const" else "")
            elif source.startswith("\t", i) and not stack and constant and not source[i:].startswith("\tconst"):
                constant = ""
        c = source[i]
        if c == "#":
            i = source.find("\n", i)
            i = n if i < 0 else i
            continue
        if c == '"':
            j = i + 1
            while source[j] != '"':
                j += 2 if source[j] == "\\" else 1
            j += 1
            text = unquote(source[i:j])
            after = source[j:j + 40].lstrip()
            is_key = after.startswith(":") and bool(stack) and stack[-1][0] == "{"
            if is_key:
                stack[-1][3] = text
            else:
                yield i, j, text, [(s[0], s[1]) for s in stack], (stack[-1][3] if stack else ""), constant
            i = j
            continue
        if c in "([{":
            name = re.search(r"([\w.]+)$", source[max(0, i - 60):i]) if c == "(" else None
            stack.append([name.group(1) if name else c, 0, "", ""])
        elif c in ")]}" and stack:
            stack.pop()
        elif c == "," and stack:
            stack[-1][1] += 1
        i += 1


def joined(source: str, found: list) -> list:
    """Strings added together where they stand ("a " + "b") are one text."""
    out = []
    for item in found:
        if out and re.fullmatch(r"[\s\\]*\+[\s\\]*", source[out[-1][1]:item[0]]) and out[-1][3] == item[3]:
            last = out[-1]
            out[-1] = (last[0], item[1], last[2] + item[2], *last[3:])
        else:
            out.append(item)
    return out


def wordy(text: str) -> bool:
    return bool(re.search(r"[A-Za-z]{2}", text))


def texts_in(name: str, source: str) -> list[Text]:
    out: list[Text] = []
    singular = ""
    for start, _, text, calls, key, constant in joined(source, list(literals(source))):
        call, argument = (calls[-1][0].split(".")[-1], calls[-1][1]) if calls else ("", 0)
        dotted = calls[-1][0] if calls else ""
        if call == "tr" or dotted == "Words.t" or (name == "words.gd" and dotted == "t"):
            if argument == 0:
                out.append(Text(text))
        elif call in ("tr_n", "translate_plural"):
            if argument == 0:
                singular = text
            elif argument == 1:
                out.append(Text(singular, text))
        elif name == "lessons.gd" and any(c.split(".")[-1] in LESSON_CALLS for c, _ in calls):
            inner = next((c.split(".")[-1], a) for c, a in reversed(calls) if c.split(".")[-1] in LESSON_CALLS)
            if inner[1] in LESSON_CALLS[inner[0]] and wordy(text) and not re.match(r"%s-|[a-z]+-[a-z]|[a-z]+$", text) and calls[-1][0] not in ("{", "["):
                out.append(Text(text))
        elif (name, constant) in TABLES:
            which = TABLES[(name, constant)]
            wanted = which is None or (key in which if isinstance(which, set) else calls and calls[-1][0] == "[" and argument in which)
            if wanted and wordy(text):
                out.append(Text(text))
        elif re.match(r"\*[^;]* ; \w", text):  # what a file window calls a kind of file
            out.append(Text(text.split(" ; ", 1)[1]))
    return out


def collect() -> list[Text]:
    """Every text in the game, once, in the order the files have them."""
    found: dict[str, Text] = {}

    def add(text: Text, file: str) -> None:
        if not text.id.strip():
            return
        known = found.setdefault(text.id, text)
        if text.plural and not known.plural:
            known.plural = text.plural
        if file not in known.files:
            known.files.append(file)

    for path in sorted(SCRIPTS.rglob("*.gd")):
        name = path.relative_to(SCRIPTS).as_posix()
        if name in ("playtest.gd", "self_check.gd"):
            continue
        for text in texts_in(name, path.read_text(encoding="utf-8").replace("\r\n", "\n")):
            add(text, name)
    for path in ANALYSER_STEPS:
        for stage in re.findall(r'report\("([^"]+)"', path.read_text(encoding="utf-8")):
            add(Text(stage), "the song analyser")
    for text in OTHERS:
        add(Text(text), "the song analyser" if text.islower() else "screens/settings_screen.gd")
    return list(found.values())


# ---- translation files -------------------------------------------------------------------------------

def quote(text: str) -> str:
    escaped = text.replace("\\", "\\\\").replace('"', '\\"').replace("\t", "\\t")
    if "\n" in text:
        lines = escaped.split("\n")
        parts = [line + "\\n" for line in lines[:-1]] + ([lines[-1]] if lines[-1] else [])
        return '""\n' + "\n".join(f'"{part}"' for part in parts)
    return f'"{escaped}"'


def write(path: Path, header: list[str], texts: list[Text], translated: bool) -> str:
    out = ['msgid ""', "msgstr " + quote("\n".join(header) + "\n"), ""]
    for t in texts:
        out += [f"# {note}" for note in t.notes] + [f"#: {file.replace(' ', '_')}" for file in t.files]
        flags = (["fuzzy"] if t.fuzzy else []) + (["c-format"] if "%" in t.id else [])
        out += ["#, " + ", ".join(flags)] if flags else []
        out.append("msgid " + quote(t.id))
        if t.plural:
            out.append("msgid_plural " + quote(t.plural))
            forms = t.texts if translated and t.texts else [""] * plural_forms(header)
            out += [f"msgstr[{i}] " + quote(form) for i, form in enumerate(forms)]
        else:
            out.append("msgstr " + quote(t.texts[0] if translated and t.texts else ""))
        out.append("")
    text = "\n".join(out)
    if path:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8", newline="\n")
    return text


def plural_forms(header: list[str]) -> int:
    found = re.search(r"nplurals=(\d+)", "\n".join(header))
    return int(found.group(1)) if found else 2


def read(path: Path) -> tuple[list[str], dict[str, Text]]:
    """The header's lines, and the texts by their English."""
    header: list[str] = []
    out: dict[str, Text] = {}
    for block in path.read_text(encoding="utf-8").replace("\r\n", "\n").split("\n\n"):
        text, where = Text(""), ""
        seen = False
        for line in block.split("\n"):
            if line.startswith("#"):
                if line.startswith("#,"):
                    text.fuzzy = "fuzzy" in line
                elif line.startswith("# "):
                    text.notes.append(line[2:])
                continue
            found = re.match(r'(msgid_plural|msgid|msgstr(?:\[\d+\])?)?\s*(".*")$', line)
            if not found:
                continue
            value = ast.literal_eval(found.group(2))
            if found.group(1):
                where = found.group(1)
                if where.startswith("msgstr"):
                    text.texts.append("")
            seen = True
            if where == "msgid":
                text.id += value
            elif where == "msgid_plural":
                text.plural += value
            else:
                text.texts[-1] += value
        if seen and text.id == "":
            header = [line for line in text.texts[0].split("\n") if line]
        elif seen:
            out[text.id] = text
    return header, out


LIST_HEADER = [f"Project-Id-Version: {PROJECT}", "MIME-Version: 1.0", "Content-Type: text/plain; charset=UTF-8",
               "Content-Transfer-Encoding: 8bit", "Plural-Forms: nplurals=2; plural=(n != 1);"]


def places(text: str) -> list[str]:
    """What the game fills in: %d, %s, %+d, %.1f... (%% is only a per cent sign)."""
    return [p for p in re.findall(r"%[-+0]*\d*(?:\.\d+)?[a-zA-Z%]", text) if p != "%%"]


def problems(code: str, header: list[str], texts: dict[str, Text]) -> list[str]:
    out = []
    for t in texts.values():
        if t.fuzzy or not any(t.texts):
            continue
        sources = [t.id] + [t.plural or t.id] * (len(t.texts) - 1)
        if t.plural and len(t.texts) != plural_forms(header):
            out.append(f"{code}: {t.id!r} needs {plural_forms(header)} forms, not {len(t.texts)}")
        for source, said in zip(sources, t.texts):
            if not said:
                out.append(f"{code}: one form of {t.id!r} is empty")
            elif places(source) != places(said):
                out.append(f"{code}: {said!r} must have {' '.join(places(source)) or 'no places to fill in'}, in that order, as {source!r} has")
            elif "%" in source and ("%%" in source) != ("%%" in said) and places(source):
                out.append(f"{code}: {said!r} needs its per cent sign written %%")
            elif (source[: len(source) - len(source.lstrip())], source[len(source.rstrip()):]) != \
                    (said[: len(said) - len(said.lstrip())], said[len(said.rstrip()):]):
                out.append(f"{code}: {said!r} must begin and end with the same spaces as {source!r}")
    return out


def languages() -> list[Path]:
    return sorted(FOLDER.glob("*.po"))


def merged(path: Path, texts: list[Text]) -> tuple[list[str], list[Text], int]:
    header, known = read(path)
    out = []
    for t in texts:
        old = known.get(t.id)
        keep = old is not None and bool(old.plural) == bool(t.plural)
        out.append(Text(t.id, t.plural, t.files, old.texts if keep else [], old.fuzzy if keep else False, old.notes if keep else []))
    gone = sum(1 for id in known if id not in {t.id for t in texts} and any(known[id].texts))
    return header, out, gone


def update() -> int:
    texts = collect()
    write(LIST, LIST_HEADER, texts, False)
    words = sum(len(t.id.split()) for t in texts)
    print(f"{LIST.relative_to(ROOT).as_posix()}: {len(texts)} texts, {words} words")
    for path in languages():
        header, mine, gone = merged(path, texts)
        write(path, header, mine, True)
        done = sum(1 for t in mine if any(t.texts) and not t.fuzzy)
        print(f"{path.name}: {done} of {len(mine)} translated" + (f", {gone} no longer used and dropped" if gone else ""))
    return check()


def new(code: str) -> int:
    path = FOLDER / f"{code}.po"
    if path.exists():
        print(f"{path.name} is there already")
        return 1
    header = [f"Project-Id-Version: {PROJECT}", f"Language: {code}", "MIME-Version: 1.0", "Content-Type: text/plain; charset=UTF-8",
              "Content-Transfer-Encoding: 8bit", "Plural-Forms: nplurals=2; plural=(n != 1);",
              "X-Status: draft"]
    write(path, header, collect(), True)
    print(f"{path.relative_to(ROOT).as_posix()} is ready to fill in. Check its Plural-Forms, and take out \"X-Status: draft\" when "
          "somebody who speaks the language has gone through it: until then the game doesn't choose it by itself.")
    return 0


def check() -> int:
    """Exits with 1 when the list is out of date or a translation would break what it's shown in."""
    texts = collect()
    wrong = []
    fresh = write(None, LIST_HEADER, texts, False)
    if not LIST.exists() or LIST.read_text(encoding="utf-8").replace("\r\n", "\n") != fresh:
        wrong.append("godot/i18n/riffline.pot is out of date: run python scripts/translations.py update")
    for path in languages():
        header, known = read(path)
        wrong += problems(path.stem, header, known)
        if {t.id for t in texts} != set(known):
            wrong.append(f"{path.name} is out of date: run python scripts/translations.py update")
    for line in wrong:
        print(line)
    return 1 if wrong else 0


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("what", choices=["update", "new", "check"])
    parser.add_argument("code", nargs="?", help="a language's two-letter code, for new")
    options = parser.parse_args()
    if options.what == "new":
        if not re.fullmatch(r"[a-z]{2,3}(_[A-Z]{2})?", options.code or ""):
            parser.error("new needs a language code, such as fr or pt_BR")
        return new(options.code)
    return update() if options.what == "update" else check()


if __name__ == "__main__":
    sys.exit(main())
