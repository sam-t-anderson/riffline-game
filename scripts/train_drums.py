"""Train Riffline's drum detector (src/riffline/engine/drum_model.py) on open data.

    python scripts/train_drums.py prepare --gmd /data/groove --hits /data/stemgmd_hits --guitars /data/guitarset --out /data/drumfeats
    python scripts/train_drums.py train --feats /data/drumfeats --out one.pt --width 2 --heaviest 4 --crashes 0.06
    python scripts/train_drums.py join --feats /data/drumfeats --weights one.pt two.pt three.pt --out src/riffline/engine/drums.pt

Data (all CC BY 4.0):
* Groove MIDI Dataset v1.0.0 (Magenta): 13.6 h of drummers on a Roland TD-11, with
  every hit as MIDI, split into train / validation / test by the authors.
* StemGMD single hits (Zenodo 7882857): one-shots of nine pieces from ten acoustic
  kits at ten velocities, used to play the same performances back as acoustic drums.
* GuitarSet (Zenodo 3371780): guitars, to stand beside the drums.

Every performance is used six times: twice as it is (the e-kit's sound, and an acoustic kit), and four times out of
a made-up song from which Demucs separated the drums, as it does from a player's songs (scripts/drum_mixes.py). Two of
the ten kits only play for the validation, which also chooses the thresholds. The detector is the mean of
several networks (`join`): the first is the one from before December 2026, trained by this script as it was then
(git show 4dd4131:scripts/train_drums.py). The recordings Riffline is evaluated on
are never used for training. `prepare` needs a graphics card to be done in minutes rather than a day.
"""

from __future__ import annotations

import argparse
import csv
import random
import sys
import time
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import drum_mixes as dx  # noqa: E402
from riffline.engine import drum_model as dm  # noqa: E402

# Groove MIDI (Roland TD-11) notes -> detector classes (Gillick et al. 2019's reduction, with
# open/closed hi-hat kept apart and toms by size).
GMD_MAP = {36: "kick", 38: "snare", 40: "snare", 37: "snare", 48: "tom1", 50: "tom1", 45: "tom2", 47: "tom2",
           43: "tom3", 58: "tom3", 46: "hihat-open", 26: "hihat-open", 42: "hihat", 22: "hihat", 44: "hihat",
           49: "crash", 55: "crash", 57: "crash", 52: "crash", 51: "ride", 59: "ride", 53: "ride"}
CLASS_INDEX = {c: i for i, c in enumerate(dm.CLASSES)}
HELD_BACK = ("portland", "socal")  # kits only the validation hears
DULL = 73  # the mel band at 5 kHz
WAYS = {"train": ("ekit", "acoustic", "song", "song2", "song3", "ekit-song"), "validation": ("ekit", "acoustic", "song", "ekit-song")}


# ---- preparing -----------------------------------------------------------------------------------

def targets(notes: list[dx.Hit], frames: int) -> np.ndarray:
    tgt = np.zeros((frames, len(dm.CLASSES)), dtype=np.uint8)
    for t, piece, _ in notes:
        f = int(round(t * dm.SR / dm.HOP))
        if 0 <= f < frames:
            tgt[f, CLASS_INDEX[piece]] = 1
    return tgt


_WORKER: dict = {}


def _init_worker(hits: str, guitars: str) -> None:
    _WORKER["kits"] = dx.load_kits(Path(hits))
    _WORKER["guitars"] = sorted(Path(guitars).rglob("*_mic.wav"))


def _make(job: tuple[int, dict, str, str]) -> tuple[str, np.ndarray, list[dx.Hit], bool]:
    """One performance one way: its name, its sound (2, samples), its hits, and whether the drums must be separated."""
    import pretty_midi

    i, row, base, way = job
    split = row["split"]
    rng = random.Random(f"{i} {way}")
    midi = pretty_midi.PrettyMIDI(str(Path(base) / row["midi_filename"]))
    notes = sorted((n.start, GMD_MAP[n.pitch], n.velocity) for inst in midi.instruments for n in inst.notes if n.pitch in GMD_MAP)
    kits = {k: v for k, v in _WORKER["kits"].items() if (k in HELD_BACK) == (split != "train")}
    kit = kits[rng.choice(sorted(kits))]
    bpm = float(row["bpm"])
    if way.startswith("ekit"):
        y = dx.read(Path(base) / row["audio_filename"])
        if way == "ekit-song":  # the drummer's own playing, with crashes over it
            crashes = [n for n in dx.with_crashes(notes, bpm, y.shape[1] / dx.SR, rng, only_add=True) if n not in notes]
            loud = float(np.abs(y).max()) + 1e-9
            over = dx.play(crashes, y.shape[1], kit, rng)
            y = y + over * loud / (float(np.abs(over).max()) + 1e-9) * rng.uniform(0.3, 0.9) if crashes else y
            notes = sorted(notes + crashes)
    else:
        samples = int((max((n[0] for n in notes), default=0.0) + 2.0) * dx.SR)
        notes = dx.with_crashes(notes, bpm, samples / dx.SR, rng)
        y = dx.play(notes, samples, kit, rng)
    if split == "train" or way != "ekit":
        y = dx.recorded(y, rng)
    song = "song" in way
    if song:
        y = dx.mix(y, dx.band(y.shape[1], bpm, _WORKER["guitars"], rng), rng)
    elif split == "train":
        y = y / (float(np.abs(y).max()) + 1e-9) * 10 ** (rng.uniform(-14, 0) / 20)
    return f"{split}-{i:04d}-{way}", y.astype(np.float32), notes, song


def _separator():
    """A function that takes the drums out of a song, on the graphics card where there is one. As the pipeline does."""
    import torch
    from demucs.apply import apply_model
    from demucs.pretrained import get_model
    from riffline.engine.separate import DEMUCS_MODEL

    device = "cuda" if torch.cuda.is_available() else "cpu"
    model = get_model(DEMUCS_MODEL).eval()

    def drums(y: np.ndarray) -> np.ndarray:
        wav = torch.from_numpy(y)
        ref = wav.mean(0)
        mean, std = ref.mean(), ref.std() + 1e-8
        with torch.no_grad():
            parts = apply_model(model, ((wav - mean) / std)[None], device=device, split=True, overlap=0.25, progress=False)[0]
        return (parts[model.sources.index("drums")].cpu() * std).numpy()
    return drums


def _keep(out: Path, name: str, y: np.ndarray, notes: list[dx.Hit]) -> None:
    import librosa

    feats = dm.features(librosa.resample(y.mean(axis=0), orig_sr=dx.SR, target_sr=dm.SR))
    np.savez(out / f"{name}.npz", x=feats.astype(np.float16), y=targets(notes, len(feats)))


def prepare(args) -> None:
    from collections import deque
    from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    info = next(Path(args.gmd).rglob("info.csv"))
    rows = [r for r in csv.DictReader(info.open(encoding="utf-8")) if r.get("audio_filename")]
    jobs = [(i, r, str(info.parent), way) for i, r in enumerate(rows) for way in WAYS.get(r["split"], ())
            if not (out / f"{r['split']}-{i:04d}-{way}.npz").exists()]
    random.Random(0).shuffle(jobs)
    drums, started, seconds, waiting, n = _separator(), time.time(), 0.0, deque(), 0
    with ProcessPoolExecutor(args.workers, initializer=_init_worker, initargs=(args.hits, args.guitars)) as pool, ThreadPoolExecutor(6) as writers:
        rest = iter(jobs)
        kept: deque = deque()
        while True:
            while len(waiting) < args.workers * 3 and (job := next(rest, None)) is not None:
                waiting.append(pool.submit(_make, job))
            if not waiting:
                break
            name, y, notes, song = waiting.popleft().result()
            kept.append(writers.submit(_keep, out, name, drums(y) if song else y, notes))
            while len(kept) > 24:
                kept.popleft().result()
            n, seconds = n + 1, seconds + y.shape[1] / dx.SR
            if n % 200 == 0:
                print(f"  {n}/{len(jobs)}: {seconds / 3600:.1f} h of sound in {time.time() - started:.0f} s", flush=True)
        for k in kept:
            k.result()
    print(f"prepared {len(jobs)} ({seconds / 3600:.1f} h) in {time.time() - started:.0f} s")


# ---- training ------------------------------------------------------------------------------------

def load_split(feats: Path, split: str, ways: tuple[str, ...]) -> list[tuple[str, np.ndarray, np.ndarray]]:
    data = []
    for f in sorted(feats.glob(f"{split}-*.npz")):
        way = f.stem.split("-", 2)[2]
        if way in ways:
            with np.load(f) as d:
                data.append((way, d["x"], d["y"]))
    return data


def f_measure(prob: np.ndarray, truth: np.ndarray, thr: float) -> tuple[int, int, int]:
    """(right, played, heard) within 50 ms."""
    p = prob
    est = np.flatnonzero((p[1:-1] >= thr) & (p[1:-1] >= p[:-2]) & (p[1:-1] > p[2:])) + 1
    ref = np.flatnonzero(truth)
    i = j = right = 0
    while i < len(ref) and j < len(est):
        if abs(int(ref[i]) - int(est[j])) <= 5:
            right, i, j = right + 1, i + 1, j + 1
        elif ref[i] < est[j]:
            i += 1
        else:
            j += 1
    return right, len(ref), len(est)


def f1(counts: np.ndarray) -> float:
    return 200.0 * counts[0] / max(1, counts[1] + counts[2])


def train(args) -> None:
    import torch

    torch.manual_seed(args.seed)
    rng = np.random.default_rng(args.seed)
    device = "cuda" if torch.cuda.is_available() else "cpu"
    ways = tuple(args.ways.split(",")) if args.ways else WAYS["train"]
    train_set, valid_set = load_split(Path(args.feats), "train", ways), load_split(Path(args.feats), "validation", WAYS["validation"])
    crop, batch = 400, args.batch
    gap = np.zeros((crop, dm.N_MELS), np.float16)
    xs = torch.from_numpy(np.concatenate([a for _, x, _ in train_set for a in (x, gap)])).to(device)
    hard = torch.from_numpy(np.concatenate([a for _, _, y in train_set for a in (y, gap[:, : len(dm.CLASSES)])]).astype(np.float32)).to(device)
    counts, total = hard.sum(0), len(hard)
    print(f"train {len(train_set)} files, {total * dm.HOP / dm.SR / 3600:.1f} h; validation {len(valid_set)} files; hits "
          + " ".join(f"{c}={int(k)}" for c, k in zip(dm.CLASSES, counts)), flush=True)
    # Onset frames 1.0, their neighbours 0.5: the exact frame is uncertain by 10 ms.
    ys = hard.clone()
    ys[1:] = torch.maximum(ys[1:], 0.5 * hard[:-1])
    ys[:-1] = torch.maximum(ys[:-1], 0.5 * hard[1:])
    pos_weight = torch.sqrt((total - counts) / counts.clamp(min=1)).clamp(1, args.heaviest)
    model = dm.build_model(args.width).to(device)
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.OneCycleLR(opt, max_lr=args.rate, total_steps=args.epochs * args.steps)
    loss_fn = torch.nn.BCEWithLogitsLoss(pos_weight=pos_weight)
    crashes = torch.nonzero(hard[:, CLASS_INDEX["crash"]])[:, 0].cpu().numpy()
    frames = torch.arange(crop, device=device)
    knots = torch.linspace(0, 4, dm.N_MELS, device=device)
    low = knots.floor().clamp(max=3).long()
    best, best_state = -1.0, None
    for epoch in range(args.epochs):
        model.train()
        t0, running = time.time(), 0.0
        for _ in range(args.steps):
            at = rng.integers(0, total - crop, batch)
            some = int(batch * args.crashes)  # this much of what it hears has a crash in it for sure
            at[:some] = np.clip(rng.choice(crashes, some) - rng.integers(20, crop - 20, some), 0, total - crop)
            where = torch.from_numpy(at).to(device)[:, None] + frames
            x, y = xs[where].float(), ys[where]
            # Another EQ and level, in decibels: a smooth random curve over the mel bands. (Drums separated from real
            # songs are 10 to 20 dB quieter than these.) Half of it also gets another contrast, as before December 2026.
            k = torch.rand(batch, 5, device=device) * 16.0 - 8.0
            curve = k[:, low] + (k[:, low + 1] - k[:, low]) * (knots - low)
            level = torch.rand(batch, 1, 1, device=device) * 30.0 - 26.0
            x = torch.log1p(torch.expm1(x) * 10.0 ** ((curve[:, None] + level) / 20.0))
            shift = (torch.rand(batch, 1, 1, device=device) * 0.4 - 0.3) * (torch.rand(batch, 1, 1, device=device) < 0.5)
            x = (x + shift).clamp(min=0.0)
            # A dull recording: nothing over 5 to 11 kHz. And sometimes a stretch of the bands is missing.
            end = torch.where(torch.rand(batch, device=device) < 0.3, torch.rand(batch, device=device) * (dm.N_MELS - DULL) + DULL, 1e9)
            x = x * (torch.arange(dm.N_MELS, device=device)[None] < end[:, None])[:, None]
            if rng.random() < 0.3:
                m = int(rng.integers(0, dm.N_MELS - 12))
                x[: batch // 3, :, m: m + int(rng.integers(3, 12))] = 0.0
            loss = loss_fn(model(x), y)
            opt.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 5.0)
            opt.step()
            sched.step()
            running += loss.item()
            time.sleep(args.rest)
        probs = predict_all(model, valid_set, device)
        score = {}
        for way in WAYS["validation"]:
            score[way] = [f1(sum(np.array(f_measure(p[:, c], y[:, c], 0.6)) for p, (w, _, y) in zip(probs, valid_set) if w == way)) for c in range(len(dm.CLASSES))]
        mean = float(np.mean([np.mean(score[w]) for w in ("song", "ekit-song", "ekit-song", "acoustic")]))
        print(f"epoch {epoch + 1:2d}  loss {running / args.steps:.4f}  songs " + " ".join(f"{c}={s:.0f}" for c, s in zip(dm.CLASSES, score["song"]))
              + "  e-kit songs " + " ".join(f"{c}={s:.0f}" for c, s in zip(dm.CLASSES, score["ekit-song"])) + f"  mean {mean:.1f}  ({time.time() - t0:.0f}s)", flush=True)
        if mean > best:
            best, best_state = mean, {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
    model.load_state_dict(best_state)
    probs = predict_all(model, valid_set, device)
    thresholds = {}
    for c, piece in enumerate(dm.CLASSES):
        options = []
        for thr in np.arange(0.2, 0.92, 0.05):
            got = [f1(sum(np.array(f_measure(p[:, c], y[:, c], thr)) for p, (w, _, y) in zip(probs, valid_set) if w == way)) for way in WAYS["validation"]]
            options.append((float(np.mean(got)), float(round(thr, 2)), got))
        score_, thresholds[piece], got = max(options)
        print(f"  {piece:11s} threshold {thresholds[piece]:.2f}  validation " + "  ".join(f"{w} {g:.1f}" for w, g in zip(WAYS["validation"], got)))
    torch.save({"state_dict": best_state, "width": args.width, "thresholds": thresholds, "classes": list(dm.CLASSES),
                "trained_on": "Groove MIDI Dataset, StemGMD single hits and GuitarSet (all CC BY 4.0)"}, args.out)
    print(f"saved {args.out} ({Path(args.out).stat().st_size / 1e6:.1f} MB)")


def join(args) -> None:
    """Several networks into one file, with thresholds for their mean, chosen on the validation's songs."""
    import torch

    device = "cuda" if torch.cuda.is_available() else "cpu"
    valid_set = load_split(Path(args.feats), "validation", ("acoustic", "song", "ekit-song"))
    # As quiet as drums separated from real songs are.
    valid_set = [(way, np.log1p(np.expm1(x.astype(np.float32)) * 10 ** (-14 / 20)), y) for way, x, y in valid_set]
    several, total = [], None
    for path in args.weights:
        saved = torch.load(path, map_location="cpu", weights_only=False)
        for one in saved.get("models", [saved]):
            model = dm.build_model(one.get("width", 1.0))
            model.load_state_dict({k: v.float() if v.is_floating_point() else v for k, v in one["state_dict"].items()})
            probs = predict_all(model.to(device), valid_set, device)
            total = probs if total is None else [a + b for a, b in zip(total, probs)]
            several.append({"width": one.get("width", 1.0),
                            "state_dict": {k: v.half() if v.is_floating_point() else v for k, v in one["state_dict"].items()}})
    probs = [dm.together(p / len(several)) for p in total]
    thresholds = {}
    for c, piece in enumerate(dm.CLASSES):
        options = [(f1(sum(np.array(f_measure(p[:, c], y[:, c], thr)) for p, (_, _, y) in zip(probs, valid_set))), float(round(thr, 2)))
                   for thr in np.arange(0.2, 0.92, 0.05)]
        best, thresholds[piece] = max(options)
        print(f"  {piece:11s} threshold {thresholds[piece]:.2f}  validation {best:.1f}")
    torch.save({"models": several, "thresholds": thresholds, "classes": list(dm.CLASSES),
                "trained_on": "Groove MIDI Dataset, StemGMD single hits and GuitarSet (all CC BY 4.0)"}, args.out)
    print(f"saved {args.out}: {len(several)} networks ({Path(args.out).stat().st_size / 1e6:.1f} MB)")


def predict_all(model, data, device: str) -> list[np.ndarray]:
    import torch

    model.eval()
    with torch.no_grad():
        return [torch.sigmoid(model(torch.from_numpy(x.astype(np.float32))[None].to(device)))[0].cpu().numpy() for _, x, _ in data]


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("prepare")
    a.add_argument("--gmd", required=True)
    a.add_argument("--hits", required=True)
    a.add_argument("--guitars", required=True)
    a.add_argument("--out", required=True)
    a.add_argument("--workers", type=int, default=8)
    b = sub.add_parser("train")
    b.add_argument("--feats", required=True)
    b.add_argument("--out", required=True)
    b.add_argument("--epochs", type=int, default=30)
    b.add_argument("--steps", type=int, default=400)
    b.add_argument("--batch", type=int, default=32)
    b.add_argument("--rate", type=float, default=2e-3)
    b.add_argument("--seed", type=int, default=0)
    b.add_argument("--crashes", type=float, default=0.25, help="the share of what it hears that has a crash in it for sure")
    b.add_argument("--heaviest", type=float, default=15.0, help="the most a rare piece's hits count for")
    b.add_argument("--width", type=float, default=1.0, help="how many times wider than the small network")
    b.add_argument("--rest", type=float, default=0.0, help="seconds after each step in which the graphics card is left to others")
    b.add_argument("--ways", default="", help="only these ways of hearing a performance")
    c = sub.add_parser("join")
    c.add_argument("--feats", required=True)
    c.add_argument("--weights", required=True, nargs="+")
    c.add_argument("--out", default=str(dm.WEIGHTS))
    args = p.parse_args()
    {"prepare": prepare, "train": train, "join": join}[args.cmd](args)
    return 0


if __name__ == "__main__":
    sys.exit(main())
