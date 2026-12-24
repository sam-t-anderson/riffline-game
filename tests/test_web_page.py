"""The showcase page (web/): what it offers is what a release has."""
import importlib.util
import json
import re
from pathlib import Path

import riffline

ROOT = Path(__file__).resolve().parent.parent


def test_the_page_offers_the_games_of_this_version(tmp_path, monkeypatch):
    spec = importlib.util.spec_from_file_location("web_build", ROOT / "web" / "build.py")
    build = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(build)
    monkeypatch.setattr(build, "OUT", tmp_path / "dist")
    monkeypatch.setattr(build, "ffmpeg", lambda src, dst, *options: Path(dst).write_bytes(b""))
    build.main()
    page = (tmp_path / "dist" / "index.html").read_text(encoding="utf-8")
    assert "{{" not in page
    v = riffline.__version__
    files = f"https://github.com/sam-t-anderson/riffline-game/releases/download/v{v}/"
    assert set(re.findall(r'href="(https://[^"]*/releases/download/[^"]*)"', page)) == {
        files + name for name in (f"Riffline-{v}-windows-x64.zip", f"Riffline-{v}-linux-x64.tar.gz",
                                  f"Riffline-{v}-macos-arm64.zip", f"Riffline-{v}-android-test.apk")}
    for wanted in re.findall(r'(?:src|href)="((?:img|fonts)/[^"]+)"', page) + re.findall(r"url\((?:'|\")?((?:img|fonts)/[^)'\"]+)", page):
        assert (tmp_path / "dist" / wanted).exists(), wanted
    chart = json.loads((tmp_path / "dist" / "chart.json").read_text(encoding="utf-8"))
    assert len(chart["drums"]) == 161 and len(chart["bass"]) == 128
