"""The order in which the bars of a score are played: repeats, endings, D.C., D.S., codas and Fine.

Sheet music and tabs share this. The rules are what notation programs play:

* Bars under an ending are only played on the times it's for; what follows them belongs to the same ending
  until another begins or the repeat is over. A finished ending goes back to the start even without a sign.
* After a D.C. or D.S. repeats aren't taken again, and of the endings only the last is played. A jump at or
  inside a repeat waits for the last time through.
* "Al Coda" leaves at the "to coda" sign and "al Fine" stops at Fine; a plain D.C. passes both. Every jump
  is made once. One to a sign that isn't there isn't made.
"""

from __future__ import annotations

from dataclasses import dataclass, field

MOST = 20_000  # bars once everything is written out


@dataclass
class Signs:
    starts: set[int] = field(default_factory=set)  # bars where a repeat begins
    ends: dict[int, int] = field(default_factory=dict)  # bar where one ends -> how often it's played in all
    endings: dict[int, set[int]] = field(default_factory=dict)  # bar -> the times it's for
    places: dict[str, list[int]] = field(default_factory=dict)  # "segno", "coda"... -> the bars with that sign
    leave: dict[int, set[str]] = field(default_factory=dict)  # bar -> "coda" (go there from here), "fine"
    jumps: dict[int, list[tuple[str, set[str]]]] = field(default_factory=dict)  # bar -> (to where, until what)
    nested: bool = False  # two ends for one start are a repeat in a repeat (Guitar Pro), not two in a row


@dataclass
class _Repeat:
    start: int
    end: int
    times: int


def play_order(n_bars: int, signs: Signs) -> list[tuple[int, int]]:
    """(bar, which time through it: 1, 2...) in the order they're played. Stops at MOST bars."""
    repeats = _repeats(n_bars, signs)
    written_out: list[tuple[int, int, bool]] = []  # bar, time, and whether it's the last time of every repeat it's in
    _write_out(0, n_bars - 1, repeats, signs, 1, True, written_out)
    last_times = [x for x in written_out if x[2]]
    along, at = written_out, 0
    until: set[str] = set()
    made: set[tuple[int, str]] = set()
    out: list[tuple[int, int]] = []

    def nearest(sign: str, bar: int, back: bool) -> int | None:
        """A D.S. goes back to the last segno before it, "to coda" on to the next coda; else to any there is."""
        found = signs.places.get(sign, [])
        wanted = [b for b in found if (b <= bar if back else b > bar)]
        return (max(wanted) if back else min(wanted)) if wanted else min(found, key=lambda b: abs(b - bar), default=None)

    def going_on(bar: int) -> int | None:
        """Where the music carries on from a bar for good: its last time, with the repeats that start there."""
        k = next((k for k in range(len(written_out) - 1, -1, -1) if written_out[k][0] == bar), None)
        while k and written_out[k - 1][0] >= bar:
            k -= 1
        return k

    while at < len(along) and len(out) <= MOST:
        bar, time, last = along[at]
        out.append((bar, time))
        leaving = signs.leave.get(bar, set()) & until
        if "fine" in leaving:
            break
        coda = next((nearest(x, bar, False) for x in sorted(leaving) if signs.places.get(x)), None)
        if coda is not None and going_on(coda) is not None:
            along, at, until = written_out, going_on(coda), set()
            continue
        jump = next(((to, how) for to, how in signs.jumps.get(bar, []) if (bar, to) not in made
                     and (to == "start" or signs.places.get(to))), None) if last else None
        if jump is not None:
            made.add((bar, jump[0]))
            to = 0 if jump[0] == "start" else nearest(jump[0], bar, True)
            target = next((k for k, x in enumerate(last_times) if x[0] == to), None)
            if target is not None:
                along, at, until = last_times, target, set(jump[1])
                continue
        at += 1
    return out


def _repeats(n_bars: int, signs: Signs) -> list[_Repeat]:
    out: list[_Repeat] = []
    open_: list[int] = []
    fresh = 0  # where a repeat with no sign at its start begins: after the one before it
    for i in range(n_bars):
        if i in signs.starts:
            open_.append(i)
        if i not in signs.ends:
            continue
        if out and out[-1].end >= i >= out[-1].start and i in signs.endings:  # the sign in a later ending
            out[-1].times = max(out[-1].times, signs.ends[i])
            _reach(out[-1], i, n_bars, signs)
            continue
        if signs.nested:
            start = open_[-1] if open_ else 0
            if len(open_) > 1:
                open_.pop()
        else:
            start = max([s for s in open_ if s >= fresh], default=fresh)
        repeat = _Repeat(start, i, signs.ends[i])
        _reach(repeat, i, n_bars, signs)
        out.append(repeat)
        fresh = repeat.end + 1
    for r in out:  # an ending for the third time means three times through
        for i in range(r.start, r.end + 1):
            r.times = max([r.times, *signs.endings.get(i, ())])
    return out


def _reach(repeat: _Repeat, end: int, n_bars: int, signs: Signs) -> None:
    """The endings after the sign that ends a repeat are part of it."""
    repeat.end = max(repeat.end, end)
    if not any(i in signs.endings for i in range(repeat.start, end + 1)):
        return
    while repeat.end + 1 < n_bars and repeat.end + 1 in signs.endings and repeat.end + 1 not in signs.starts:
        repeat.end += 1


def _write_out(first: int, last: int, repeats: list[_Repeat], signs: Signs, time: int, final: bool, out: list) -> None:
    i = first
    while i <= last and len(out) <= MOST:
        # The biggest repeat that starts here: what's inside it comes with it.
        here = max((r for r in repeats if r.start == i and r.end <= last), key=lambda r: r.end, default=None)
        if here is None:
            out.append((i, time, final))
            i += 1
            continue
        inside = [r for r in repeats if r is not here and here.start <= r.start and r.end <= here.end]
        for k in range(1, here.times + 1):
            end = k == here.times
            if inside:
                _write_out(here.start, here.end, inside, signs, k, final and end, out)
                continue
            now: set[int] = set()
            for bar in range(here.start, here.end + 1):
                now = signs.endings.get(bar, now)
                if not now or k in now:
                    out.append((bar, k, final and end))
            if len(out) > MOST:
                return
        i = here.end + 1
