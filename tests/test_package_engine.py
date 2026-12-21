"""scripts/package_engine.py: the song analyser as a download the game can choose from."""
import hashlib
import importlib.util
import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("package_engine", ROOT / "scripts" / "package_engine.py")
package_engine = importlib.util.module_from_spec(spec)
spec.loader.exec_module(package_engine)


def test_builds_and_their_manifest(tmp_path):
    engine = tmp_path / "riffline-engine"
    (engine / "lib").mkdir(parents=True)
    exe = "riffline-engine.exe" if sys.platform == "win32" else "riffline-engine"
    (engine / exe).write_bytes(b"analyser")
    (engine / "lib" / "weights.bin").write_bytes(b"x" * 1000)
    out = tmp_path / "downloads"
    plain = package_engine.package(engine, out, version="9.9")
    gpu = package_engine.package(engine, out, gpu="nvidia", version="9.9")
    again = package_engine.package(engine, out, version="9.9")  # (made again: it replaces the one before)
    manifest = json.loads((out / "manifest.json").read_text(encoding="utf-8"))
    assert [b["gpu"] for b in manifest["builds"]] == ["nvidia", ""] and manifest["version"] == "9.9"
    assert plain["file"] == again["file"] and gpu["file"].endswith("-nvidia.zip")
    zipped = out / again["file"]
    assert again["size"] == zipped.stat().st_size and again["sha256"] == hashlib.sha256(zipped.read_bytes()).hexdigest()
    with zipfile.ZipFile(zipped) as z:
        assert sorted(z.namelist()) == sorted([exe, "lib/weights.bin"]) and z.read(exe) == b"analyser"
    assert not list(out.glob("*.partial"))
