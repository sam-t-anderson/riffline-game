"""Song structure: name sections Intro, Verse, Chorus, Bridge and Outro.

The song is cut into blocks of four bars, starting where the music changes most
(so a two-bar intro doesn't shift every block). Two blocks are the same part of
the song when their harmony matches beat for beat (chroma, without the vocals
when stems are available), they are about as loud, and they have the same tone
colour (MFCC): a chorus often has the verse's chords but fuller, brighter sound.
Runs of the same block become one section; the loudest repeated part is the
chorus. Songs where every block sounds the same, or nothing repeats, keep plain
"Bars 1–4" names.
"""

from __future__ import annotations

import numpy as np

BLOCK_BARS = 4
SAME_PART = 0.72  # similarity above which two blocks are the same part of the song
MAX_SECTION_BARS = 8  # longer parts are split, so loops and section scores stay short


class Bars:
    """Per-bar features: the chroma of each beat, loudness (dB) and tone colour."""

    def __init__(self, downbeats: np.ndarray, times: np.ndarray, chroma: np.ndarray, loudness_db: np.ndarray,
                 timbre: np.ndarray | None, beats_per_bar: int):
        count = len(downbeats)
        self.harmony = np.zeros((count, beats_per_bar, 12))
        self.loud = np.full(count, -80.0)
        dims = 0 if timbre is None else timbre.shape[0]
        tone = np.zeros((count, dims))
        bar_of = np.searchsorted(downbeats, np.asarray(times) + 1e-3, side="right") - 1
        for b in range(count):
            cols = np.flatnonzero(bar_of == b)
            if not len(cols):
                continue
            for k, c in enumerate(cols[:beats_per_bar]):
                v = chroma[:, c]
                self.harmony[b, k] = v / (np.linalg.norm(v) + 1e-9)
            self.loud[b] = float(np.mean(loudness_db[cols]))
            if dims:
                tone[b] = timbre[:, cols].mean(axis=1)
        if dims:
            # In standard deviations across the song, floored so a song that hardly
            # changes doesn't turn tiny differences into big ones.
            spread = tone.std(axis=0)
            spread = np.maximum(spread, 0.5 * np.median(spread) + 1e-6)
            tone = (tone - tone.mean(axis=0)) / spread
        self.tone = tone
        self.filled = np.linalg.norm(self.harmony, axis=-1) > 0  # [bars, beats]
        # Bar-to-bar harmonic similarity: the mean cosine of matching beats.
        cos = np.einsum("ikc,jkc->ijk", self.harmony, self.harmony)
        both = self.filled[:, None, :] & self.filled[None, :, :]
        self.H = np.where(both.any(-1), (cos * both).sum(-1) / np.maximum(both.sum(-1), 1), 0.0)

    def __len__(self) -> int:
        return len(self.loud)

    def similarity(self, a: int, b: int, n: int) -> float:
        """How alike the blocks of n bars starting at bars a and b are (0-1)."""
        n = min(n, len(self) - a, len(self) - b)
        if n <= 0:
            return 0.0
        harmonic = float(np.mean([self.H[a + k, b + k] for k in range(n)]))
        louder = abs(float(np.mean(self.loud[a:a + n]) - np.mean(self.loud[b:b + n])))
        factor = float(np.exp(-max(0.0, louder - 1.5) / 3.0))
        if self.tone.shape[1]:
            apart = float(np.sqrt(np.mean((self.tone[a:a + n].mean(0) - self.tone[b:b + n].mean(0)) ** 2)))
            factor *= float(np.exp(-max(0.0, apart - 0.6)))
        return harmonic * factor



def novelty(bars: Bars, width: int = BLOCK_BARS) -> np.ndarray:
    """How much the music changes at the start of each bar: one minus the
    similarity of the bars just before and just after it. Inside a section that
    repeats a four-bar progression the two sides match at any bar; at a section
    boundary they match least when compared from exactly that bar."""
    n = len(bars)
    out = np.zeros(n)
    for b in range(2, n - 1):
        w = min(width, b, n - b)  # at least two bars a side: single bars are too noisy
        if w >= 2:
            out[b] = 1.0 - bars.similarity(b - w, b, w)
    return out


def _blocks(count: int, offset: int) -> list[tuple[int, int]]:
    """(first bar, length) of each block when blocks start at bar `offset`."""
    out = [(offset + i, BLOCK_BARS) for i in range(0, count - offset - BLOCK_BARS + 1, BLOCK_BARS)]
    covered = offset + len(out) * BLOCK_BARS
    if covered < count:
        out.append((covered, count - covered))
    return out


def label_blocks(bars: Bars) -> tuple[int, list[tuple[int, int]], list[int]]:
    """Choose where blocks start (the bars before that are a lead-in), then give
    each block the label of the earlier block it matches, or a new one."""
    change = novelty(bars)
    # Only peaks count, by how far they stand above the bars either side: the
    # change is spread over neighbouring bars, which would otherwise outvote it.
    padded = np.concatenate([[np.inf], change, [np.inf]])
    peaks = np.maximum(0.0, change - np.maximum(padded[:-2], padded[2:]))
    phase = [peaks[o::BLOCK_BARS].sum() for o in range(BLOCK_BARS)]
    offset = int(np.argmax(phase)) if max(phase) > 1.15 * phase[0] + 0.02 else 0
    blocks = _blocks(len(bars), offset)
    labels: list[int] = []
    for i, (a, n) in enumerate(blocks):
        best, best_label = 0.0, -1
        for j in range(i):
            sim = bars.similarity(blocks[j][0], a, min(n, blocks[j][1]))
            if sim > best:
                best, best_label = sim, labels[j]
        labels.append(best_label if best >= SAME_PART else (max(labels) + 1 if labels else 0))
    return offset, blocks, labels


def name_runs(runs: list[tuple[int, int, int]], loud: np.ndarray) -> list[str] | None:
    """The kind of part (Intro, Verse, Pre-chorus, Chorus, Bridge, Outro) of each run
    of (label, first bar, bars); None when nothing repeats."""
    count: dict[int, int] = {}
    for label, _, _ in runs:
        count[label] = count.get(label, 0) + 1
    repeated = [label for label, c in count.items() if c >= 2 and label >= 0]
    if not repeated or len({label for label, _, _ in runs if label >= 0}) < 2:
        return None

    def loudness(label: int) -> float:
        return float(np.mean([np.mean(loud[a:a + n]) for lab, a, n in runs if lab == label]))

    kind: dict[int, str] = {}
    if len(repeated) == 1:
        kind[repeated[0]] = "Verse"
    else:
        chorus = max(repeated, key=lambda lab: (loudness(lab), count[lab]))
        kind[chorus] = "Chorus"
        for label in repeated:
            if label == chorus:
                continue
            before_chorus = sum(1 for i, r in enumerate(runs[:-1]) if r[0] == label and runs[i + 1][0] == chorus)
            others = [lab for lab in repeated if lab not in (chorus, label)]
            is_pre = before_chorus >= max(1, count[label] - 1) and any(count[o] >= count[label] for o in others)
            kind[label] = "Pre-chorus" if is_pre else "Verse"
    first_repeat = next(i for i, r in enumerate(runs) if r[0] in kind)
    last_repeat = max(i for i, r in enumerate(runs) if r[0] in kind)
    bases = []
    for i, (label, _, _) in enumerate(runs):
        if label in kind:
            bases.append(kind[label])
        elif i < first_repeat:
            bases.append("Intro")
        elif i > last_repeat:
            bases.append("Outro")
        else:
            bases.append("Bridge")
    return bases


def number_names(bases: list[str]) -> list[str]:
    """Verse 1, Chorus 1, Verse 2...; Intro, Bridge and Outro only get a number
    when there is more than one."""
    totals: dict[str, int] = {}
    for base in bases:
        totals[base] = totals.get(base, 0) + 1
    seen: dict[str, int] = {}
    out = []
    for base in bases:
        seen[base] = seen.get(base, 0) + 1
        numbered = totals[base] > 1 or base in ("Verse", "Chorus", "Pre-chorus")
        out.append(f"{base} {seen[base]}" if numbered else base)
    return out


def structure_sections(downbeats: np.ndarray, end: float, times: np.ndarray, chroma: np.ndarray,
                       loudness_db: np.ndarray, beats_per_bar: int,
                       timbre: np.ndarray | None = None) -> list[dict] | None:
    """Sections named by their part of the song, or None to keep bar numbers.

    `times[i]` is where column i of `chroma`, `loudness_db` and `timbre` (MFCCs
    without the first, loudness, coefficient) starts; usually a beat."""
    downbeats = np.asarray(downbeats, dtype=float)
    if len(downbeats) < 4 * BLOCK_BARS:
        return None
    bars = Bars(downbeats, times, chroma, loudness_db, timbre, beats_per_bar)
    offset, blocks, labels = label_blocks(bars)
    runs: list[list[int]] = []
    if offset:
        # The bars before the first block: usually an intro, but when the beat
        # tracker missed the song's first bar they are the end of a phrase of the
        # part that follows; then they join it.
        first_label = labels[0] if labels else -1
        tails = [bars.similarity(0, a + n - offset, offset) for (a, n), lab in zip(blocks, labels)
                 if lab == first_label and n == BLOCK_BARS]
        runs.append([first_label if tails and max(tails) >= SAME_PART else -1, 0, offset])
    for (a, n), label in zip(blocks, labels):
        if runs and runs[-1][0] == label:
            runs[-1][2] += n
        else:
            runs.append([label, a, n])
    bases = name_runs([tuple(r) for r in runs], bars.loud)
    if bases is None:
        return None
    merged: list[list] = []  # [base, first bar, bars]: neighbouring intro/bridge/outro runs become one
    for (_, first, length), base in zip(runs, bases):
        if merged and merged[-1][0] == base and base in ("Intro", "Bridge", "Outro"):
            merged[-1][2] += length
        else:
            merged.append([base, first, length])
    names = number_names([m[0] for m in merged])

    def bar_start(b: int) -> float:
        return float(downbeats[b]) if b < len(downbeats) else end

    sections = []
    lead_in = downbeats[0] > 1.0
    for (base, first, length), name in zip(merged, names):
        parts = max(1, int(np.ceil(length / MAX_SECTION_BARS)))
        size = int(np.ceil(length / parts))
        for p in range(parts):
            a, b = first + p * size, min(first + length, first + (p + 1) * size)
            if a >= b:
                continue
            start = 0.0 if (lead_in and a == 0 and base == "Intro") else bar_start(a)
            sections.append({"name": name if parts == 1 else f"{name} (part {p + 1})",
                             "start": round(start, 3), "end": round(bar_start(b), 3), "bars": [a + 1, b]})
    if not lead_in:
        sections[0]["start"] = 0.0  # a pickup or count-in before the first bar belongs to it
    elif sections[0]["start"] > 0.0:
        bar = float(np.median(np.diff(downbeats)))
        if not sections[0]["name"].startswith("Intro") and downbeats[0] <= 1.25 * bar + 0.5:
            sections[0]["start"] = 0.0  # the beat tracker missed this part's first bar
        else:
            sections.insert(0, {"name": "Intro", "start": 0.0, "end": round(float(downbeats[0]), 3)})
    return sections
