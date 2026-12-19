"""Tutorials (built-in lessons with a metronome) and "Learn this song" walkthroughs.

A lesson is a list of steps. A step loops a stretch of the chart at a speed,
optionally in wait mode (the song stops until you play the note) or with the
speed trainer (every clean pass adds 5 % until full speed), and passes when
you reach the step's accuracy.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ..engine.theory import pc_name
from .instruments import DEFAULT_TUNINGS
from .song import Song, validate_chart


@dataclass
class Step:
    title: str
    text: str
    kind: str = "play"  # "play" | "info" | "tune"
    start: float | None = None  # None = whole chart
    end: float | None = None
    speed: float = 1.0
    wait: bool = False
    trainer: bool = False  # ramp from `speed` up to 100 %
    pass_accuracy: float = 0.8


@dataclass
class Lesson:
    id: str
    title: str
    play_as: str
    description: str
    song: Song
    steps: list[Step] = field(default_factory=list)


# ---- building tiny charts ------------------------------------------------------------------

class _Chart:
    """Accumulates notes on a beat grid after a one-bar count-in."""

    def __init__(self, bpm: float):
        self.bpm = bpm
        self.beat = 60.0 / bpm
        self.cursor = 4  # beats; bar 1 is the count-in
        self.notes: list[dict] = []
        self.chords: list[dict] = []

    def t(self, beat: float) -> float:
        return round(beat * self.beat, 4)

    def note(self, midi: int, beats: float = 1, string: int | None = None, fret: int | None = None,
             at: float | None = None, advance: bool = True) -> None:
        start = self.cursor if at is None else at
        n = {"t": self.t(start), "d": round(beats * self.beat * 0.9, 4), "midi": midi, "vel": 0.8, "diff": 1}
        if string is not None:
            n.update(string=string, fret=fret)
        self.notes.append(n)
        if advance and at is None:
            self.cursor += beats

    def drum(self, piece: str, midi: int, at: float) -> None:
        self.notes.append({"t": self.t(at), "piece": piece, "midi": midi, "vel": 0.8, "diff": 1})

    def chord(self, name: str, midi: list[int], beats: float, frets: list[int | None] | None = None) -> None:
        c = {"t": self.t(self.cursor), "d": round(beats * self.beat, 4), "name": name, "midi": midi, "diff": 1}
        if frets is not None:
            c["frets"] = frets
        self.chords.append(c)
        self.cursor += beats

    def song(self, lesson_id: str, title: str, instrument: str, extra: dict | None = None) -> Song:
        total_beats = int(self.cursor) + 4
        beats = [self.t(b) for b in range(total_beats)]
        track = {"instrument": instrument, "source": "lesson", "notes": self.notes}
        if instrument != "drums":
            track["chords"] = self.chords
        track.update(extra or {})
        chart = {
            "format": "riffline-chart", "version": 1,
            "song": {"title": title, "artist": "Riffline lessons", "durationSec": beats[-1] + self.beat},
            "audio": {"mix": None, "stems": {}},
            "tempo": {"bpm": self.bpm, "beats": beats, "downbeats": beats[::4], "beatsPerBar": 4},
            "sections": [{"name": "Count-in", "start": 0.0, "end": self.t(4)},
                         {"name": title, "start": self.t(4), "end": beats[-1]}],
            "key": {"tonic": "C", "mode": "major", "name": "C major", "confidence": 1.0},
            "reference": {"a4Hz": 440.0, "offsetCents": 0.0},
            "tracks": {instrument: track},
        }
        return Song(lesson_id, validate_chart(chart), None, "lesson")


def _two_steps(slow_text: str, fast_text: str, slow: float = 0.75) -> list[Step]:
    return [Step("Slowly, at your pace", slow_text, wait=True, speed=slow, pass_accuracy=1.0),
            Step("Now in time", fast_text, speed=slow, trainer=True, pass_accuracy=0.8)]


TUNE_TEXT = ("Play each open string and turn its tuning peg until the needle sits in the middle. "
             "Low notes take a moment to read, so let each string ring.")


def _guitar_lessons() -> list[Lesson]:
    tuning = DEFAULT_TUNINGS["guitar"]["strings"]
    lessons = []
    tune = _Chart(70)
    lessons.append(Lesson("guitar-tune", "Tune your guitar", "guitar",
                          "Get every string in tune before you play.", tune.song("guitar-tune", "Tune up", "guitar"),
                          [Step("Tune up", TUNE_TEXT, kind="tune")]))

    c = _Chart(70)
    for s, open_pitch in enumerate(tuning):
        for _ in range(4):
            c.note(open_pitch, 1, s, 0)
    lessons.append(Lesson("guitar-open", "Open strings", "guitar",
                          "Pick each string without fretting, from the thickest to the thinnest.",
                          c.song("guitar-open", "Open strings", "guitar", {"tuning": DEFAULT_TUNINGS["guitar"]}),
                          _two_steps("Each lane is one string. Pick the string whose name is on the note.",
                                     "Same again, this time with the click. Pick on every beat.")))

    c = _Chart(70)
    for s in (0, 1):
        for fret in (1, 2, 3, 4, 4, 3, 2, 1):
            c.note(tuning[s] + fret, 1, s, fret)
    lessons.append(Lesson("guitar-frets", "First frets", "guitar",
                          "One finger per fret: index on 1, middle on 2, ring on 3, pinky on 4.",
                          c.song("guitar-frets", "First frets", "guitar", {"tuning": DEFAULT_TUNINGS["guitar"]}),
                          _two_steps("Press just behind the fret wire. Switch to Diagram view (F2) to see the neck.",
                                     "Keep one finger per fret and play with the click.")))

    c = _Chart(80)
    shapes = [("E5", [0, 2, None, None, None, None]), ("A5", [None, 0, 2, None, None, None]),
              ("G5", [3, 5, None, None, None, None]), ("D5", [None, 5, 7, None, None, None])]
    for _ in range(2):
        for name, frets in shapes:
            midi = [tuning[s] + f for s, f in enumerate(frets) if f is not None]
            c.chord(name, midi, 2, frets)
    lessons.append(Lesson("guitar-power", "Power chords", "guitar",
                          "Two-note chords that rock music is built on.",
                          c.song("guitar-power", "Power chords", "guitar", {"tuning": DEFAULT_TUNINGS["guitar"]}),
                          _two_steps("Fret the two notes shown and strum only those strings.",
                                     "Change shapes in time: two beats each.")))

    c = _Chart(70)
    em, g = [0, 2, 2, 0, 0, 0], [3, 2, 0, 0, 0, 3]
    for _ in range(3):
        for name, frets in (("Em", em), ("G", g)):
            c.chord(name, [tuning[s] + f for s, f in enumerate(frets)], 4, frets)
    lessons.append(Lesson("guitar-chords", "First chords: Em and G", "guitar",
                          "Two open chords that sound great together.",
                          c.song("guitar-chords", "Em and G", "guitar", {"tuning": DEFAULT_TUNINGS["guitar"]}),
                          _two_steps("Diagram view shows exactly where each finger goes. Strum all six strings.",
                                     "Strum once per bar, then change chord on the click.", 0.7)))

    c = _Chart(76)
    shapes = [("G", [3, 2, 0, 0, 0, 3]), ("D", [None, None, 0, 2, 3, 2]), ("Em", [0, 2, 2, 0, 0, 0]),
              ("C", [None, 3, 2, 0, 1, 0])]
    for _ in range(2):
        for name, frets in shapes:
            c.chord(name, [tuning[s] + f for s, f in enumerate(frets) if f is not None], 4, frets)
    lessons.append(Lesson("guitar-four", "Four chords: G D Em C", "guitar",
                          "The progression behind countless songs.",
                          c.song("guitar-four", "G D Em C", "guitar", {"tuning": DEFAULT_TUNINGS["guitar"]}),
                          _two_steps("Skip the strings marked as not played in the diagram.",
                                     "Up to full speed: one strum per bar.", 0.7)))

    c = _Chart(80)
    # Down, down-up, (miss the down) up-down-up: the strum every busker knows. None is the missed stroke.
    pattern = [1, 0.5, 0.5, None, 0.5, 0.5, 0.5]
    for _ in range(2):
        for name, frets in shapes:
            for beats in pattern:
                if beats is None:
                    c.cursor += 0.5
                else:
                    c.chord(name, [tuning[s] + f for s, f in enumerate(frets) if f is not None], beats, frets)
    lessons.append(Lesson("guitar-strum", "Strumming: down and up", "guitar",
                          "A strumming pattern over G D Em C: down, down-up, up-down-up, a bar each.",
                          c.song("guitar-strum", "Strumming", "guitar", {"tuning": DEFAULT_TUNINGS["guitar"]}),
                          _two_steps("Keep your hand moving down and up with the beat; strum on the gems.",
                                     "The pattern in time, one bar per chord.", 0.6)))
    lessons.append(_hammer_lesson("guitar", [(3, 2), (2, 2), (4, 1)]))
    return lessons


def _hammer_lesson(play_as: str, spots: list[tuple[int, int]]) -> Lesson:
    """A bar for each (string, fret), twice: pick the open string, hammer on, pull off, rest."""
    c = _Chart(70)
    for _ in range(2):
        for string, fret in spots:
            open_pitch = DEFAULT_TUNINGS[play_as]["strings"][string]
            c.note(open_pitch, 1, string, 0)
            c.note(open_pitch + fret, 1, string, fret)
            c.notes[-1]["tech"] = "hammer"
            c.note(open_pitch, 1, string, 0)
            c.notes[-1]["tech"] = "pull"
            c.cursor += 1
    return Lesson(f"{play_as}-hammer", "Hammer-ons and pull-offs", play_as,
                  "Three notes from a single pick: let your fretting hand do the rest.",
                  c.song(f"{play_as}-hammer", "Hammer-ons and pull-offs", play_as, {"tuning": DEFAULT_TUNINGS[play_as]}),
                  _two_steps("Pick the open string. For h, bring a finger down hard on the fret. For p, pull it off "
                             "sideways so the open string rings.",
                             "Keep the three notes even, and as loud as each other.", 0.7))


def _bass_lessons() -> list[Lesson]:
    tuning = DEFAULT_TUNINGS["bass"]
    strings = tuning["strings"]
    lessons = [Lesson("bass-tune", "Tune your bass", "bass", "Get every string in tune before you play.",
                      _Chart(70).song("bass-tune", "Tune up", "bass"), [Step("Tune up", TUNE_TEXT, kind="tune")])]
    c = _Chart(70)
    for s, p in enumerate(strings):
        for _ in range(4):
            c.note(p, 1, s, 0)
    lessons.append(Lesson("bass-open", "Open strings", "bass", "Pluck each string, thickest first.",
                          c.song("bass-open", "Open strings", "bass", {"tuning": tuning}),
                          _two_steps("Each lane is one string. Alternate your index and middle fingers.",
                                     "Now with the click, one note per beat.")))
    c = _Chart(80)
    for root, s, f in [(28, 0, 0), (33, 1, 0), (35, 1, 2), (28, 0, 0)]:
        for _ in range(4):
            c.note(root, 1, s, f)
    lessons.append(Lesson("bass-roots", "Root notes: E A B", "bass", "Bass players hold the band together with roots.",
                          c.song("bass-roots", "Root notes", "bass", {"tuning": tuning}),
                          _two_steps("Four notes on each root. B is the A string, fret 2.",
                                     "Lock in with the click.")))
    c = _Chart(90)
    for root, s, f in [(28, 0, 0), (33, 1, 0), (35, 1, 2), (28, 0, 0)] * 2:
        for _ in range(8):
            c.note(root, 0.5, s, f)
    lessons.append(Lesson("bass-eighths", "Eighth-note groove", "bass", "Two notes per beat, steady as a clock.",
                          c.song("bass-eighths", "Eighth-note groove", "bass", {"tuning": tuning}),
                          _two_steps("Two notes per click. Keep them even.", "Up to speed, nice and steady.", 0.6)))
    c = _Chart(84)
    for (root, s, f), (fifth, s5, f5) in [((28, 0, 0), (35, 1, 2)), ((33, 1, 0), (40, 2, 2)),
                                          ((35, 1, 2), (42, 2, 4)), ((28, 0, 0), (35, 1, 2))] * 2:
        for midi, string, fret in [(root, s, f), (fifth, s5, f5), (root, s, f), (fifth, s5, f5)]:
            c.note(midi, 1, string, fret)
    lessons.append(Lesson("bass-fifths", "Roots and fifths", "bass",
                          "Root, then the fifth: one string up, two frets along. Half of all bass lines start here.",
                          c.song("bass-fifths", "Roots and fifths", "bass", {"tuning": tuning}),
                          _two_steps("Root, fifth, root, fifth. The fifth is always the same shape.",
                                     "Bounce between them with the click.", 0.7)))
    lessons.append(_hammer_lesson("bass", [(2, 2), (1, 2), (3, 2)]))
    return lessons


def _keys_lessons() -> list[Lesson]:
    lessons = []
    c = _Chart(70)
    for midi in [60] * 4 + [62] * 4 + [64] * 4 + [60] * 4:
        c.note(midi, 1)
    lessons.append(Lesson("keys-c", "Find middle C", "keys",
                          "Middle C is the white key just left of the two black keys, near the middle.",
                          c.song("keys-c", "Middle C", "keys"),
                          _two_steps("Thumb on C, then D and E with your next fingers.",
                                     "Same notes with the click.")))
    c = _Chart(80)
    for midi in [60, 62, 64, 65, 67, 69, 71, 72, 72, 71, 69, 67, 65, 64, 62, 60]:
        c.note(midi, 1)
    lessons.append(Lesson("keys-scale", "C major scale", "keys",
                          "All the white keys from C to C. Tuck your thumb under after E.",
                          c.song("keys-scale", "C major scale", "keys"),
                          _two_steps("Fingers 1-2-3, thumb under to F, then 1-2-3-4-5.", "Smooth and even.")))
    c = _Chart(70)
    for name, triad in [("C", [60, 64, 67]), ("F", [60, 65, 69]), ("G", [59, 62, 67]), ("C", [60, 64, 67])] * 2:
        c.chord(name, [48 + triad[0] % 12] + triad, 4)
    lessons.append(Lesson("keys-triads", "Chords: C, F and G", "keys",
                          "Three-note chords for your right hand. Harder difficulties add a bass note.",
                          c.song("keys-triads", "C F G", "keys"),
                          _two_steps("Press all three keys together.", "Change chords on the first beat of each bar.",
                                     0.7)))
    c = _Chart(80)
    # Quarters, eighths and rests (a gap in the notes): count "1 and 2 and" as you play.
    for bar in [[(60, 1), (60, 1), (60, 1), (60, 1)], [(62, 0.5), (62, 0.5), (62, 1), (62, 0.5), (62, 0.5), (62, 1)],
                [(64, 1), (None, 1), (64, 1), (None, 1)], [(65, 0.5), (64, 0.5), (62, 0.5), (60, 0.5), (60, 2)]] * 2:
        for midi, beats in bar:
            if midi is None:
                c.cursor += beats
            else:
                c.note(midi, beats)
    lessons.append(Lesson("keys-rhythm", "Reading rhythms", "keys",
                          "Quarter notes, eighth notes and rests. Count \"1 and 2 and\" out loud as you play.",
                          c.song("keys-rhythm", "Rhythms", "keys"),
                          _two_steps("The song waits for each note; feel where it falls in the count.",
                                     "Now in time: rests are as important as notes.", 0.7)))
    return lessons


def _drum_lessons(play_as: str) -> list[Lesson]:
    word = "pad" if play_as == "pads" else "drum"
    lessons = []
    if play_as == "pads":
        c = _Chart(70)
        beat = 4
        for piece, midi in [("kick", 36), ("snare", 38), ("hihat", 42)]:
            for _ in range(4):
                c.drum(piece, midi, beat)
                beat += 1
        c.cursor = beat
        lessons.append(Lesson("pads-find", "Find your pads", "pads",
                              "Kick, snare and hi-hat live on the bottom-left pads of the Launchpad Drum layout.",
                              c.song("pads-find", "Find your pads", "drums"),
                              _two_steps("Hit the pad that lights up.", "With the click this time.")))
    c = _Chart(80)
    for bar in range(4):
        for b in range(4):
            beat = 4 + bar * 4 + b
            c.drum("kick" if b in (0, 2) else "snare", 36 if b in (0, 2) else 38, beat)
    c.cursor = 20
    lessons.append(Lesson(f"{play_as}-kicksnare", "Kick and snare", play_as,
                          f"The backbone of rock: kick on 1 and 3, snare on 2 and 4 ({word}s).",
                          c.song(f"{play_as}-kicksnare", "Kick and snare", "drums"),
                          _two_steps("Each drum has its own track. Kick notes ride the middle track to the pedal.",
                                     "Lock in with the click.")))
    c = _Chart(80)
    for i in range(32):
        c.drum("hihat", 42, 4 + i * 0.5)
    c.cursor = 20
    lessons.append(Lesson(f"{play_as}-hats", "Hi-hat eighths", play_as, "Two even hi-hat hits per beat.",
                          c.song(f"{play_as}-hats", "Hi-hat eighths", "drums"),
                          _two_steps("Steady, even strokes.", "Keep it even at full speed.", 0.6)))
    c = _Chart(90)
    for bar in range(4):
        for e in range(8):
            beat = 4 + bar * 4 + e * 0.5
            if e == 0 and bar == 0:
                c.drum("crash", 49, beat)
            else:
                c.drum("hihat", 42, beat)
            if e in (0, 4):
                c.drum("kick", 36, beat)
            if e in (2, 6):
                c.drum("snare", 38, beat)
    c.cursor = 20
    lessons.append(Lesson(f"{play_as}-rock", "Your first rock beat", play_as,
                          "Hi-hat eighths over kick and snare, with a crash to start.",
                          c.song(f"{play_as}-rock", "Rock beat", "drums"),
                          _two_steps("Put the hands and feet together slowly.", "Groove it up to speed.", 0.6)))
    c = _Chart(80)
    at = 4.0
    for beats, n in [(1, 4), (0.5, 8), (0.25, 16), (0.5, 8)]:  # quarters, eighths, sixteenths, eighths
        for i in range(n):
            c.drum("snare", 38, at)
            at += beats
    c.cursor = at
    lessons.append(Lesson(f"{play_as}-reading", "Reading rhythms: 4, 8, 16", play_as,
                          "One bar each of quarter notes, eighth notes and sixteenth notes on the snare.",
                          c.song(f"{play_as}-reading", "Reading rhythms", "drums"),
                          _two_steps("Alternate hands: right, left, right, left.", "Keep the hands even at speed.", 0.6)))
    c = _Chart(84)
    for bar in range(4):
        last = bar == 3
        for e in range(8):
            beat = 4 + bar * 4 + e * 0.5
            if last and e >= 4:  # the fill: snare, snare, tom 1, floor tom
                c.drum(["snare", "snare", "tom1", "tom3"][e - 4], [38, 38, 48, 43][e - 4], beat)
                continue
            c.drum("crash" if e == 0 and bar == 0 else "hihat", 49 if e == 0 and bar == 0 else 42, beat)
            if e in (0, 4):
                c.drum("kick", 36, beat)
            if e in (2, 6):
                c.drum("snare", 38, beat)
    c.drum("crash", 49, 20)
    c.drum("kick", 36, 20)
    c.cursor = 21
    lessons.append(Lesson(f"{play_as}-fill", "Your first fill", play_as,
                          "Three bars of beat, then a fill down the toms and a crash on the one.",
                          c.song(f"{play_as}-fill", "First fill", "drums"),
                          _two_steps("Play the fill slowly; the crash lands with the kick.", "Beat, fill, crash, in time.",
                                     0.6)))
    c = _Chart(84)
    for bar in range(4):
        for e in range(8):
            beat = 4 + bar * 4 + e * 0.5
            c.drum("hihat-open" if e == 7 else "hihat", 46 if e == 7 else 42, beat)
            if e in (0, 4):
                c.drum("kick", 36, beat)
            if e in (2, 6):
                c.drum("snare", 38, beat)
    c.drum("hihat", 42, 20)
    c.drum("kick", 36, 20)
    c.cursor = 21
    how = ("Lift your foot off the hi-hat pedal for each ring, and press it down again for the next note. No pedal? "
           "Any hi-hat hit counts." if play_as == "drums" else
           "For each ring, play the open hi-hat: on a Launchpad, the pad right above the closed one.")
    lessons.append(Lesson(f"{play_as}-openhat", "Open hi-hats", play_as,
                          "A rock beat with the hi-hat open on the last eighth of every bar. Open notes are drawn as rings.",
                          c.song(f"{play_as}-openhat", "Open hi-hats", "drums"),
                          _two_steps(how, "Let it ring, then cut it off on the one.", 0.6)))
    return lessons


def tutorials() -> dict[str, list[Lesson]]:
    return {"guitar": _guitar_lessons(), "bass": _bass_lessons(), "keys": _keys_lessons(),
            "drums": _drum_lessons("drums"), "pads": _drum_lessons("pads")}


# ---- "Learn this song" ------------------------------------------------------------------------

def learn_song(song: Song, play_as: str, has_targets) -> Lesson:
    """Walk through a song: tune, then each section slowly, then up to speed,
    joining sections as you go, then the whole song.

    has_targets(start, end) -> bool skips sections where this part is silent.
    """
    chart = song.chart
    track = song.track(play_as) or {}
    key, tempo = chart.get("key", {}), chart["tempo"]
    chords = list(dict.fromkeys(c["name"] for c in track.get("chords", [])))
    intro = f"This song is in {key.get('name', '?')} at about {round(tempo['bpm'])} BPM."
    if chords:
        intro += f" It uses these chords: {', '.join(chords[:10])}."
    steps = [Step("About this song", intro, kind="info")]
    tuning = track.get("tuning")
    if tuning:
        ref = chart.get("reference", {})
        extra = f" The recording is tuned to A = {ref['a4Hz']} Hz." if abs(ref.get("offsetCents", 0)) >= 10 else ""
        strings = " ".join(pc_name(s, song.flats) for s in tuning["strings"])
        steps.append(Step("Tune up", f"Tune to {tuning['name']} ({strings}).{extra}", kind="tune"))

    sections = [s for s in chart.get("sections", []) if has_targets(s["start"], s["end"])]
    for i, sec in enumerate(sections):
        steps.append(Step(f"{sec['name']}: slowly", "Take it at your own pace: the song waits for each note.",
                          start=sec["start"], end=sec["end"], speed=0.6, wait=True, pass_accuracy=0.95))
        steps.append(Step(f"{sec['name']}: up to speed",
                          "Each clean pass (90 %) speeds the song up 5 % until it's at full speed.",
                          start=sec["start"], end=sec["end"], speed=0.6, trainer=True, pass_accuracy=0.9))
        if i % 2 == 1:
            prev = sections[i - 1]
            steps.append(Step(f"{prev['name']} + {sec['name']}", "Now join the two sections together.",
                              start=prev["start"], end=sec["end"], speed=0.8, trainer=True, pass_accuracy=0.85))
    steps.append(Step("The whole song", "Play it from start to finish.", speed=1.0, pass_accuracy=0.75))
    return Lesson(f"learn-{song.id}-{play_as}", f"Learn: {song.title}", play_as,
                  "A guided walkthrough of this song.", song, steps)
