"""Train Riffline's drum detector (src/riffline/engine/drum_model.py) on open data.

    python scripts/train_drums.py prepare --gmd /data/groove --hits /data/stemgmd_hits --bleed /data/guitarset --out /data/drumfeats
    python scripts/train_drums.py train --feats /data/drumfeats --epochs 30
    # writes src/riffline/engine/drums.pt (weights + per-piece thresholds)

Data (both CC BY 4.0):
* Groove MIDI Dataset v1.0.0 (Magenta): 13.6 h of drummers on a Roland TD-11, with
  every hit as MIDI, split into train / validation / test by the authors.
* StemGMD single hits (Zenodo 7882857): one-shots of nine pieces from ten acoustic
  kits at ten velocities, used to play the same performances back as acoustic drums.

Every training performance is used twice: the e-kit audio, and an acoustic re-render
with a random kit. Both get random EQ, room, level and a little instrument bleed (from
GuitarSet guitar, CC BY 4.0, and synthetic bass), so the model is used to drum stems
separated from real songs. Thresholds are chosen per piece on the validation split; the
Riffline evaluation datasets are never used for training.
"""

from __future__ import annotations

import argparse
import csv
import json
import random
import sys
import time
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
from riffline.engine import drum_model as dm  # noqa: E402

# Groove MIDI (Roland TD-11) notes -> detector classes (Gillick et al. 2019's reduction, with
# open/closed hi-hat kept apart and toms by size).
GMD_MAP = {36: "kick", 38: "snare", 40: "snare", 37: "snare", 48: "tom1", 50: "tom1", 45: "tom2", 47: "tom2",
           43: "tom3", 58: "tom3", 46: "hihat-open", 26: "hihat-open", 42: "hihat", 22: "hihat", 44: "hihat",
           49: "crash", 55: "crash", 57: "crash", 52: "crash", 51: "ride", 59: "ride", 53: "ride"}
CLASS_INDEX = {c: i for i, c in enumerate(dm.CLASSES)}


# ---- audio helpers -----------------------------------------------------------------------------

def load_mono(path: Path, sr: int = dm.SR) -> np.ndarray:
    import librosa

    y, _ = librosa.load(str(path), sr=sr, mono=True)
    return y.astype(np.float32)


def random_eq(y: np.ndarray, rng: random.Random) -> np.ndarray:
    """Low and high shelves of ±9 dB and a peaking band: different kits, mics and mixes."""
    from scipy.signal import sosfilt, butter

    out = y.copy()
    low = butter(2, rng.uniform(100, 400), btype="low", fs=dm.SR, output="sos")
    high = butter(2, rng.uniform(2000, 8000), btype="high", fs=dm.SR, output="sos")
    out += (10 ** (rng.uniform(-9, 9) / 20) - 1) * sosfilt(low, y)
    out += (10 ** (rng.uniform(-9, 9) / 20) - 1) * sosfilt(high, y)
    return out


def random_room(y: np.ndarray, rng: random.Random) -> np.ndarray:
    if rng.random() < 0.4:
        return y
    length = int(dm.SR * rng.uniform(0.2, 1.2))
    t = np.arange(length) / dm.SR
    ir = np.random.default_rng(rng.randrange(1 << 30)).standard_normal(length) * np.exp(-t * rng.uniform(4, 12))
    ir[0] = 1.0 / rng.uniform(0.05, 0.4)
    from scipy.signal import fftconvolve

    wet = fftconvolve(y, ir.astype(np.float32))[: len(y)]
    return (wet / (np.max(np.abs(wet)) + 1e-9) * np.max(np.abs(y))).astype(np.float32)


def bleed(length: int, rng: random.Random, guitar: list[Path]) -> np.ndarray:
    """What separation leaves behind: a little guitar and a sine bass line."""
    out = np.zeros(length, dtype=np.float32)
    if guitar and rng.random() < 0.7:
        g = load_mono(rng.choice(guitar))
        if len(g):
            g = np.tile(g, int(np.ceil(length / len(g))))[:length]
            out += g * 10 ** (rng.uniform(-38, -22) / 20) / (np.max(np.abs(g)) + 1e-9)
    if rng.random() < 0.6:
        t = np.arange(length) / dm.SR
        freq = np.repeat([rng.uniform(41, 110) for _ in range(length // dm.SR + 1)], dm.SR)[:length]
        out += 10 ** (rng.uniform(-36, -24) / 20) * np.sin(2 * np.pi * np.cumsum(freq) / dm.SR).astype(np.float32)
    return out


# ---- StemGMD one-shots ---------------------------------------------------------------------------

STEMGMD_PIECES = {"kick": "kick", "snare": "snare", "hihat_closed": "hihat", "hihat_open": "hihat-open",
                  "hi_tom": "tom1", "mid_tom": "tom2", "low_tom": "tom3", "crash_left": "crash", "ride": "ride"}


def load_kits(root: Path) -> dict[str, dict[str, list[tuple[int, np.ndarray]]]]:
    """kit -> piece -> [(velocity, samples)] from <kit>/<piece>-<layer 0-9>.wav (velocities 30-127)."""
    kits: dict[str, dict[str, list]] = {}
    for wav in sorted(root.rglob("*.wav")):
        name, _, layer = wav.stem.rpartition("-")
        piece = STEMGMD_PIECES.get(name)
        if piece is None or not layer.isdigit():
            continue
        velocity = int(round(30 + int(layer) * 97 / 9))
        kits.setdefault(wav.parent.name, {}).setdefault(piece, []).append((velocity, load_mono(wav)))
    for kit in kits.values():
        for hits in kit.values():
            hits.sort(key=lambda x: x[0])
    return kits


def render(notes: list[tuple[float, str, int]], length: int, kit: dict) -> np.ndarray:
    out = np.zeros(length + dm.SR * 3, dtype=np.float32)
    for t, piece, vel in notes:
        layers = kit.get(piece)
        if not layers:
            continue
        sample = min(layers, key=lambda x: abs(x[0] - vel))[1]
        start = int(t * dm.SR)
        end = min(len(out), start + len(sample))
        if end > start:
            out[start:end] += sample[: end - start] * (0.5 + 0.5 * vel / 127)
    return out[:length]


# ---- preparing -----------------------------------------------------------------------------------

def targets(notes: list[tuple[float, str, int]], frames: int) -> np.ndarray:
    tgt = np.zeros((frames, len(dm.CLASSES)), dtype=np.uint8)
    for t, piece, _ in notes:
        f = int(round(t * dm.SR / dm.HOP))
        if 0 <= f < frames:
            tgt[f, CLASS_INDEX[piece]] = 1
    return tgt


_WORKER: dict = {}


def _init_worker(hits: str, bleed_root: str) -> None:
    _WORKER["kits"] = load_kits(Path(hits)) if hits else {}
    _WORKER["guitar"] = sorted(Path(bleed_root).rglob("*_mic.wav")) if bleed_root else []


def _prepare_one(job: tuple[int, dict, str, str]) -> str:
    import pretty_midi

    i, row, base, out = job
    rng = random.Random(1000 + i)
    kits, guitar = _WORKER["kits"], _WORKER["guitar"]
    midi = pretty_midi.PrettyMIDI(str(Path(base) / row["midi_filename"]))
    notes = sorted((n.start, GMD_MAP[n.pitch], n.velocity) for inst in midi.instruments for n in inst.notes
                   if n.pitch in GMD_MAP)
    y = load_mono(Path(base) / row["audio_filename"])
    split = row["split"]
    variants = [("ekit", y)]
    if kits and split == "train":
        variants.append(("acoustic", render(notes, len(y), kits[rng.choice(sorted(kits))])))
    for tag, audio in variants:
        if split == "train":
            audio = random_room(random_eq(audio, rng), rng)
            audio = audio * 10 ** (rng.uniform(-12, 0) / 20) + bleed(len(audio), rng, guitar)
        feats = dm.features(audio)
        np.savez_compressed(Path(out) / f"{split}-{i:04d}-{tag}.npz", x=feats.astype(np.float16),
                            y=targets(notes, len(feats)))
    return row["audio_filename"]


def prepare(args) -> None:
    from concurrent.futures import ProcessPoolExecutor

    gmd, out = Path(args.gmd), Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    info = next(gmd.rglob("info.csv"))
    rows = [r for r in csv.DictReader(info.open(encoding="utf-8")) if r.get("audio_filename")]
    jobs = [(i, r, str(info.parent), str(out)) for i, r in enumerate(rows)]
    started = time.time()
    with ProcessPoolExecutor(max_workers=args.workers, initializer=_init_worker,
                             initargs=(args.hits, args.bleed)) as pool:
        for n, _ in enumerate(pool.map(_prepare_one, jobs, chunksize=4), 1):
            if n % 100 == 0:
                print(f"  {n}/{len(jobs)} ({time.time() - started:.0f}s)", flush=True)
    print(f"prepared {len(jobs)} performances in {time.time() - started:.0f}s")


# ---- training ------------------------------------------------------------------------------------

def load_split(feats: Path, split: str) -> list[tuple[np.ndarray, np.ndarray]]:
    data = []
    for f in sorted(feats.glob(f"{split}-*.npz")):
        with np.load(f) as d:
            data.append((d["x"].astype(np.float32), d["y"].astype(np.float32)))
    return data


def soften(y: np.ndarray) -> np.ndarray:
    """Onset frames 1.0, their neighbours 0.5: the exact frame is uncertain by ±10 ms."""
    soft = y.copy()
    soft[1:] = np.maximum(soft[1:], 0.5 * y[:-1])
    soft[:-1] = np.maximum(soft[:-1], 0.5 * y[1:])
    return soft


def f_measure(prob: np.ndarray, truth: np.ndarray, thr: float) -> float:
    import mir_eval

    est = [f for f in range(1, len(prob) - 1) if prob[f] >= thr and prob[f] >= prob[f - 1] and prob[f] > prob[f + 1]]
    ref = np.nonzero(truth)[0]
    if not len(ref):
        return float("nan")
    t = dm.HOP / dm.SR
    return mir_eval.onset.f_measure(ref * t, np.array(est) * t, window=0.05)[0] if est else 0.0


def train(args) -> None:
    import torch

    torch.manual_seed(0)
    rng = np.random.default_rng(0)
    feats = Path(args.feats)
    train_set, valid_set = load_split(feats, "train"), load_split(feats, "validation")
    print(f"train {len(train_set)} files, {sum(len(x) for x, _ in train_set) * dm.HOP / dm.SR / 3600:.1f} h; "
          f"validation {len(valid_set)} files")
    counts = sum(y.sum(axis=0) for _, y in train_set)
    total = sum(len(y) for _, y in train_set)
    pos_weight = torch.tensor(np.clip(np.sqrt((total - counts) / np.maximum(counts, 1)), 1, 30), dtype=torch.float32)
    model = dm.build_model()
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.OneCycleLR(opt, max_lr=2e-3, total_steps=args.epochs * args.steps)
    loss_fn = torch.nn.BCEWithLogitsLoss(pos_weight=pos_weight)
    crop, batch = 400, 16
    weights = np.array([len(x) for x, _ in train_set], dtype=float)
    weights /= weights.sum()
    best, best_state = -1.0, None
    for epoch in range(args.epochs):
        model.train()
        t0, running = time.time(), 0.0
        for _ in range(args.steps):
            xs, ys = [], []
            for k in rng.choice(len(train_set), size=batch, p=weights):
                x, y = train_set[k]
                s = int(rng.integers(0, max(1, len(x) - crop)))
                xc, yc = x[s: s + crop], y[s: s + crop]
                if len(xc) < crop:
                    xc = np.pad(xc, ((0, crop - len(xc)), (0, 0)))
                    yc = np.pad(yc, ((0, crop - len(yc)), (0, 0)))
                # Feature-space EQ and level: a smooth random curve over the mel bands.
                curve = np.interp(np.arange(dm.N_MELS), np.linspace(0, dm.N_MELS, 5), rng.uniform(-0.6, 0.6, 5))
                xs.append(np.maximum(0.0, xc + curve + rng.uniform(-0.8, 0.4)).astype(np.float32))
                ys.append(soften(yc))
            logits = model(torch.from_numpy(np.stack(xs)))
            loss = loss_fn(logits, torch.from_numpy(np.stack(ys)))
            opt.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 5.0)
            opt.step()
            sched.step()
            running += float(loss)
        # Validation: F-measure per class at 0.5.
        model.eval()
        probs = predict_all(model, valid_set)
        scores = []
        for c in range(len(dm.CLASSES)):
            vals = [f_measure(p[:, c], y[:, c], 0.5) for p, (_, y) in zip(probs, valid_set)]
            vals = [v for v in vals if not np.isnan(v)]
            scores.append(np.mean(vals) if vals else 0.0)
        mean = float(np.mean(scores))
        print(f"epoch {epoch + 1:2d}  loss {running / args.steps:.4f}  valid F "
              + " ".join(f"{c}={s * 100:.0f}" for c, s in zip(dm.CLASSES, scores))
              + f"  mean {mean * 100:.1f}  ({time.time() - t0:.0f}s)", flush=True)
        if mean > best:
            best, best_state = mean, {k: v.detach().clone() for k, v in model.state_dict().items()}
            # Save the best so far every time, so a stopped run still leaves a usable model.
            torch.save({"state_dict": best_state, "thresholds": {c: 0.5 for c in dm.CLASSES},
                        "classes": list(dm.CLASSES), "epoch": epoch + 1}, str(dm.WEIGHTS) + ".partial")
    model.load_state_dict(best_state)
    probs = predict_all(model, valid_set)
    thresholds = {}
    for c, piece in enumerate(dm.CLASSES):
        options = []
        for thr in np.arange(0.2, 0.85, 0.05):
            vals = [f_measure(p[:, c], y[:, c], thr) for p, (_, y) in zip(probs, valid_set)]
            vals = [v for v in vals if not np.isnan(v)]
            options.append((np.mean(vals) if vals else 0.0, float(round(thr, 2))))
        score, thr = max(options)
        thresholds[piece] = thr
        print(f"  {piece:11s} threshold {thr:.2f}  validation F {score * 100:.1f}")
    torch.save({"state_dict": model.state_dict(), "thresholds": thresholds, "classes": list(dm.CLASSES),
                "trained_on": "Groove MIDI Dataset (CC BY 4.0) + StemGMD single hits (CC BY 4.0)"}, str(dm.WEIGHTS))
    print(f"saved {dm.WEIGHTS} ({dm.WEIGHTS.stat().st_size / 1e6:.1f} MB)")


def predict_all(model, data) -> list[np.ndarray]:
    import torch

    out = []
    with torch.no_grad():
        for x, _ in data:
            out.append(torch.sigmoid(model(torch.from_numpy(x).unsqueeze(0)))[0].numpy())
    return out


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("prepare")
    a.add_argument("--gmd", required=True)
    a.add_argument("--hits", default="")
    a.add_argument("--bleed", default="")
    a.add_argument("--out", required=True)
    a.add_argument("--workers", type=int, default=12)
    b = sub.add_parser("train")
    b.add_argument("--feats", required=True)
    b.add_argument("--epochs", type=int, default=30)
    b.add_argument("--steps", type=int, default=150)
    args = p.parse_args()
    import torch

    torch.set_num_threads(max(1, (torch.get_num_threads())))
    prepare(args) if args.cmd == "prepare" else train(args)
    return 0


if __name__ == "__main__":
    sys.exit(main())
