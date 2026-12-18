"""Give the demo song a pad kit (finger drumming), cut from its own stems exactly as an
imported song's is: a pad for each drum piece, each bass pitch and each chord.

    python scripts/make_demo_padkit.py [song folder]   (default: godot/songs/demo)

Writes pads/*.ogg and the chart's "pads" entry; everything else is left as it is.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
import soundfile as sf

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
from riffline.engine import padkit  # noqa: E402
from riffline.engine.chords import ChordSegment  # noqa: E402
from riffline.engine.decode import write_ogg  # noqa: E402
from riffline.engine.theory import LABEL_QUALITY, ChordName, key_uses_flats, name_to_pc  # noqa: E402


def main() -> None:
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "godot" / "songs" / "demo"
    chart_path = folder / "chart.json"
    chart = json.loads(chart_path.read_text(encoding="utf-8"))
    stems: dict[str, np.ndarray] = {}
    sr = 0
    for name, rel in chart["audio"]["stems"].items():
        data, sr = sf.read(folder / rel, dtype="float32", always_2d=True)
        stems[name] = data.T
    chords = []
    source = chart["tracks"].get("keys") or chart["tracks"].get("guitar") or {}
    for c in source.get("chords", []):
        chords.append(ChordSegment(t=float(c["t"]), d=float(c["d"]),
                                   chord=ChordName(name_to_pc(c["root"]), LABEL_QUALITY.get(c["quality"], ""))))
    flats = key_uses_flats(name_to_pc(chart["key"]["tonic"]), chart["key"]["mode"])
    pads = padkit.build(stems, sr, chart["tracks"], chords, flats, folder, write_ogg)
    if pads is None:
        raise SystemExit("this song has no drum stem")
    chart["pads"] = pads
    chart_path.write_text(json.dumps(chart, indent=1, ensure_ascii=False), encoding="utf-8")
    print(f"{len(pads['sounds'])} pads, {len(pads['notes'])} pad notes")


if __name__ == "__main__":
    main()
