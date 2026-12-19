"""The texts for translators (scripts/translations.py): all of them, up to date, and safe to show."""
import importlib.util
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("translations", ROOT / "scripts" / "translations.py")
translations = importlib.util.module_from_spec(spec)
sys.modules["translations"] = translations
spec.loader.exec_module(translations)


def test_the_list_and_every_language_are_up_to_date(capsys):
    """If this fails after changing a text: python scripts/translations.py update"""
    assert translations.check() == 0, capsys.readouterr().out
    assert len(translations.collect()) > 1000


def ids(name: str, source: str) -> list:
    return [(t.id, t.plural) if t.plural else t.id for t in translations.texts_in(name, source)]


def test_finds_texts_wherever_they_are_written():
    assert ids("a.gd", '''
const X := {"not": "This one"}
func f():  # tr("nor this")
	label.text = tr("One") if a == "b" else tr("Two %s") % tr_n("%d song", "%d songs", n)
	b.text = Words.t("A long one, " \\
		+ "in two halves.")
	open(["*.mid ; MIDI files"])
''') == ["One", "Two %s", ("%d song", "%d songs"), "A long one, in two halves.", "MIDI files"]
    assert ids("lessons.gd", '''
static func g() -> Array:
	return [lesson("drums-first", "First beat", play_as, "Boom and " + "clap.", c.song("x", "Beat", "drums"),
		_two_steps("Slowly." if play_as == "drums" else "On pads.", "In time.", 0.8))]
''') == ["First beat", "Boom and clap.", "Beat", "Slowly.", "On pads.", "In time."]
    assert ids("fail_meter.gd", 'const LEVELS := {"easy": {"label": "Forgiving", "icon": "Leaf"}}\n') == ["Forgiving"]
    assert ids("screens/welcome.gd", 'const TILES := [\n\t["guitar", "Guitar", "Electric"],\n]\n') == ["Guitar", "Electric"]


def test_files_survive_being_read_and_written(tmp_path):
    texts = [translations.Text("Plain", files=["a.gd"], texts=["Llano"]),
             translations.Text('Two\nlines with "quotes"', files=["a.gd", "b c.gd"], texts=["Dos\nlíneas"]),
             translations.Text("%d song", "%d songs", ["a.gd"], ["%d canción", "%d canciones"]),
             translations.Text("Doubtful", files=["a.gd"], texts=["¿?"], fuzzy=True, notes=["ask somebody"])]
    path = tmp_path / "es.po"
    header = ["Language: es", "Plural-Forms: nplurals=2; plural=(n != 1);"]
    translations.write(path, header, texts, True)
    again, known = translations.read(path)
    assert again == header
    for t in texts:
        assert (known[t.id].plural, known[t.id].texts, known[t.id].fuzzy, known[t.id].notes) == (t.plural, t.texts, t.fuzzy, t.notes)


def test_a_translation_that_would_break_is_caught():
    def wrong(id: str, *said: str, plural: str = "") -> int:
        return len(translations.problems("es", ["nplurals=2"], {id: translations.Text(id, plural, [], list(said))}))

    assert wrong("%d of %s", "%d de %s") == 0
    assert wrong("%d of %s", "%s de %d") == 1            # the game fills them in by order
    assert wrong("%d%% done", "%d% hecho") >= 1
    assert wrong("90 % or more", "un 90 % o más") == 0   # not a place: only a per cent sign
    assert wrong("%d song", "%d canción", plural="%d songs") == 1
    assert wrong(" at the end ", "al final") == 1
    assert wrong("Not yet", "") == 0
