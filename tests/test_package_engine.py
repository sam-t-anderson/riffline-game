"""scripts/package_engine.py: the song analyser as a download the game can choose from."""
import hashlib
import importlib.util
import json
import sys
import zipfile
from pathlib import Path

import pytest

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


def test_nvidias_libraries_are_left_out(tmp_path, monkeypatch):
    """They're not in the zip: the manifest says which of NVIDIA's own packages have them, and there are terms to accept."""
    exe = "riffline-engine.exe" if sys.platform == "win32" else "riffline-engine"
    engine, site = tmp_path / "riffline-engine", tmp_path / "site"
    library = "nvidia/cu13/bin/fake.dll"
    for root, body in ((engine / "_internal", b"library"), (site, b"library")):
        (root / library).parent.mkdir(parents=True)
        (root / library).write_bytes(body)
    (engine / exe).write_bytes(b"analyser")
    info = site / "nvidia_fake-1.0.dist-info"
    (info / "licenses").mkdir(parents=True)
    (info / "licenses" / "License.txt").write_text("the terms", encoding="utf-8")
    (info / "METADATA").write_text("Metadata-Version: 2.1\nName: nvidia-fake\nVersion: 1.0\n", encoding="utf-8")
    (info / "RECORD").write_text(f"{library},,\nnvidia_fake-1.0.dist-info/licenses/License.txt,,\nnvidia_fake-1.0.dist-info/METADATA,,\n", encoding="utf-8")
    found = list(package_engine.metadata.distributions(path=[str(site)]))
    monkeypatch.setattr(package_engine.metadata, "distributions", lambda: found)
    asked = []

    def look_up(name, version):
        asked.append((name, version))
        return {"url": "https://files.pythonhosted.org/x.whl", "size": 5, "sha256": "ab"}

    out = tmp_path / "downloads"
    entry = package_engine.package(engine, out, gpu="nvidia", version="9.9", look_up=look_up)
    with zipfile.ZipFile(out / entry["file"]) as z:
        assert z.namelist() == [exe]
    assert asked == [("nvidia-fake", "1.0")] and entry["also"][0]["name"] == "nvidia-fake 1.0"
    terms = out / entry["terms"]["file"]
    assert "the terms" in terms.read_text(encoding="utf-8") and entry["terms"]["sha256"] == hashlib.sha256(terms.read_bytes()).hexdigest()
    assert entry["unpacked"] == len(b"analyser") + len(b"library")
    for change in (lambda: (engine / "_internal" / library).write_bytes(b"another"),  # not the package's
                   lambda: (engine / "_internal" / "nvidia" / "mystery.dll").write_bytes(b"?")):  # in no package
        change()
        with pytest.raises(SystemExit):
            package_engine.package(engine, out, gpu="nvidia", version="9.9", look_up=look_up)


def test_nothing_of_nvidias_slips_into_a_download(tmp_path):
    exe = "riffline-engine.exe" if sys.platform == "win32" else "riffline-engine"
    engine = tmp_path / "riffline-engine"
    (engine / "_internal" / "ctranslate2").mkdir(parents=True)
    (engine / exe).write_bytes(b"analyser")
    (engine / "_internal" / "ctranslate2" / "cudnn64_9.dll").write_bytes(b"NVIDIA's")
    with pytest.raises(SystemExit, match="cudnn64_9"):
        package_engine.package(engine, tmp_path / "downloads", version="9.9")
    (engine / "_internal" / "ctranslate2" / "cudnn64_9.dll").unlink()
    (engine / "_internal" / "ctranslate2" / "libcudnn-2ef5ed5c.so.9.1.0").write_bytes(b"NVIDIA's, on Linux")
    with pytest.raises(SystemExit, match="libcudnn"):
        package_engine.package(engine, tmp_path / "downloads", version="9.9")
