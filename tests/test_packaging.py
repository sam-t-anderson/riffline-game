"""What a release needs to carry, and the version it says it is."""
import importlib.util
import re
import struct
import sys
import tarfile
import time
import zlib
from pathlib import Path

import pytest

import riffline

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "godot"


def test_one_version_everywhere():
    presets = (GODOT / "export_presets.cfg").read_text(encoding="utf-8")
    version = riffline.__version__
    assert f'config/version="{version}"' in (GODOT / "project.godot").read_text(encoding="utf-8")
    assert f'version = "{version}"' in (ROOT / "pyproject.toml").read_text(encoding="utf-8")
    assert set(re.findall(r'(?:short_version|version/name)="(.+)"', presets)) == {version}
    assert set(re.findall(r'(?:file|product)_version="(.+)"', presets)) == {version + ".0"}


def test_the_demos_sounds_are_exported_as_they_are():
    """The game reads a song's .ogg files itself. Imported the usual way, Godot leaves them out of an
    export and puts its own copy in, and the demo would be silent."""
    sounds = sorted((GODOT / "songs").rglob("*.ogg"))
    assert len(sounds) > 10
    for sound in sounds:
        assert 'importer="keep"' in sound.with_name(sound.name + ".import").read_text(encoding="utf-8"), sound


def script(name):
    sys.path.insert(0, str(ROOT / "scripts"))
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_the_full_analysers_packages_are_all_listed():
    """scripts/full-build.txt has everything pyproject.toml asks the full analyser to have, at one version each."""
    collect = script("collect_licences")
    lines = [l for l in (ROOT / "scripts" / "full-build.txt").read_text(encoding="utf-8").splitlines() if l and not l.startswith("#")]
    listed = {collect.canonical(l.split("==")[0]) for l in lines}
    assert all("==" in l for l in lines)
    wanted = {collect.canonical(re.split(r"[^\w.-]", r, maxsplit=1)[0]) for r in collect.roots(True)}
    assert wanted <= listed, wanted - listed
    assert "av" not in listed  # (GPL libraries)


def test_the_linux_game_is_packed_as_it_is(tmp_path):
    """Its programs may be run once unpacked, a link stays a link, and who built it isn't in it."""
    package_game = script("package_game")
    build = tmp_path / "linux"
    (build / "riffline-engine").mkdir(parents=True)
    (build / "Riffline.x86_64").write_bytes(b"game")
    (build / "Riffline.x86_64").chmod(0o755)
    (build / "riffline-engine" / "weights.bin").write_bytes(b"x" * 1000)
    package_game.add_read_me(build / "Riffline.x86_64", "linux")
    text = (build / "READ ME.txt").read_text(encoding="utf-8")
    assert "Steam Deck" in text and "chmod +x Riffline.x86_64" in text and "Windows" not in text and "{" not in text
    if sys.platform != "win32":
        (build / "riffline-engine" / "same.bin").symlink_to("weights.bin")
    packed = package_game.pack(build / "Riffline.x86_64", "linux")
    assert packed.name == f"Riffline-{riffline.__version__}-linux-x64.tar.gz"
    with tarfile.open(packed) as t:
        entries = {e.name: e for e in t.getmembers()}
    assert "Riffline/riffline-engine/weights.bin" in entries and all(e.uname == "" and e.uid == 0 for e in entries.values())
    if sys.platform != "win32":
        assert entries["Riffline/Riffline.x86_64"].mode & 0o111 and entries["Riffline/riffline-engine/same.bin"].issym()


def test_a_stuck_export_is_stopped():
    package_game = script("package_game")
    started = time.time()
    assert package_game.run_for([sys.executable, "-c", "import time; time.sleep(60)"], 1.0) is False
    assert time.time() - started < 15
    assert package_game.run_for([sys.executable, "-c", "pass"], 30.0) is True
    with pytest.raises(SystemExit):
        package_game.run_for([sys.executable, "-c", "raise SystemExit(3)"], 30.0)


def test_what_a_linux_library_needs():
    check = script("check_linux_build")
    said = """
Dynamic Section:
  NEEDED               libasound.so.2
  NEEDED               libc.so.6
  SONAME               libx.so.1

Version References:
  required from libc.so.6:
    0x069691b4 0x00 03 GLIBC_2.34
    0x09691a75 0x00 02 GLIBC_2.2.5
  required from libstdc++.so.6:
    0x056bafd3 0x00 04 CXXABI_1.3
"""
    assert check.read_elf(said) == {"glibc": "2.34", "needs": ["libasound.so.2", "libc.so.6"]}
    assert check.read_elf("nothing")["glibc"] == "" and check.number("2.4") < check.number("2.28")
    assert check.EVERYWHERE.match("libstdc++.so.6") and not check.EVERYWHERE.match("libcrypto.so.3")


def test_what_a_mac_library_needs():
    check = script("check_mac_build")
    said = """
Load command 9
      cmd LC_BUILD_VERSION
  cmdsize 32
 platform 1
    minos 13.3
      sdk 15.0
   ntools 1
Load command 12
          cmd LC_LOAD_DYLIB
      cmdsize 56
         name @rpath/libc++.1.dylib (offset 24)
   time stamp 2 Wed Dec 31 16:00:02 1969
Load command 13
          cmd LC_LOAD_DYLIB
      cmdsize 88
         name /opt/homebrew/opt/x/lib/libx.1.dylib (offset 24)
Load command 14
          cmd LC_LOAD_DYLIB
      cmdsize 56
         name /usr/lib/libSystem.B.dylib (offset 24)
"""
    seen = check.read_macho(said)
    assert seen == {"macos": "13.3", "needs": ["@rpath/libc++.1.dylib", "/opt/homebrew/opt/x/lib/libx.1.dylib", "/usr/lib/libSystem.B.dylib"]}
    old = "      cmd LC_VERSION_MIN_MACOSX\n  cmdsize 16\n  version 10.9\n      sdk 10.9\n"
    assert check.read_macho(old)["macos"] == "10.9" and check.number("10.9") < check.number("13.3") < check.number("14")
    fine = {Path("a.dylib"): {**seen, "needs": seen["needs"][::2], "arm64": True}}
    assert check.problems(fine, {"libc++.1.dylib"}, "14.0") == []
    wrong = check.problems({Path("a.dylib"): {**seen, "arm64": False}}, set(), "13.0")
    assert len(wrong) == 4 and "processors" in wrong[0] and "13.3" in wrong[1] and "libc++" in wrong[2] and "homebrew" in wrong[3]


def test_the_mac_games_read_me(tmp_path):
    package_game = script("package_game")
    package_game.add_read_me(tmp_path / "Riffline.app", "darwin")
    text = (tmp_path / "READ ME.txt").read_text(encoding="utf-8")
    assert "open Riffline.app" in text and "Open Anyway" in text and f"macOS {package_game.oldest_mac()} or later" in text
    assert "{" not in text and "Windows" not in text and "riffline-engine" not in text


def test_what_the_build_leaves_out(tmp_path):
    ufunc = tmp_path / "_internal" / "numba" / "np" / "ufunc"
    ufunc.mkdir(parents=True)
    for name in ("tbbpool.cpython-314-x86_64-linux-gnu.so", "workqueue.cpython-314-x86_64-linux-gnu.so"):
        (ufunc / name).write_bytes(b"")
    compiled = tmp_path / "_internal" / "librosa" / "util" / "__pycache__"
    compiled.mkdir(parents=True)
    for name in ("utils._localmax-1175.py314.1.nbc", "utils._localmax-1175.py314.nbi", "utils.cpython-314.pyc"):
        (compiled / name).write_bytes(b"")
    script("build_engine").drop_strays(tmp_path)
    assert [p.name.split(".")[0] for p in ufunc.iterdir()] == ["workqueue"]
    assert [p.suffix for p in compiled.iterdir()] == [".pyc"]


def test_a_download_does_not_say_whose_computer_made_it(tmp_path):
    packer = script("package_engine")
    engine, home = tmp_path / "engine", Path("C:/Users/somebody") if sys.platform == "win32" else Path("/home/somebody")
    (engine / "_internal").mkdir(parents=True)
    (engine / ("riffline-engine.exe" if sys.platform == "win32" else "riffline-engine")).write_bytes(b"a program")
    packer.package(engine, tmp_path / "out", version="9.9", home=home)
    for said in (str(home / "a" / "b.py").encode(), home.as_posix().encode(), str(home).encode("utf-16-le"), str(home).lower().encode()):
        (engine / "_internal" / "compiled.nbc").write_bytes(b"\0\1" + said + b"\0")
        with pytest.raises(SystemExit, match="compiled.nbc"):
            packer.package(engine, tmp_path / "out", version="9.9", home=home)
    (engine / "_internal" / "compiled.nbc").write_bytes(b"look in /root/.config")  # in a container the user is nobody
    packer.package(engine, tmp_path / "out", version="9.9", home=Path("/root"))


def test_nothing_of_the_engine_shows_while_it_starts():
    """The stage's colour and no picture. An iPad's launch screen takes the picture whatever `show_image` says, and
    Godot's logo where there's none, so there is one: with nothing on it."""
    project = (GODOT / "project.godot").read_text(encoding="utf-8")
    assert "boot_splash/show_image=false" in project
    picture = GODOT / re.search(r'boot_splash/image="res://(.+)"', project).group(1)
    size, pixels = struct.unpack(">II", picture.read_bytes()[16:24]), picture.read_bytes()
    data = zlib.decompress(pixels[pixels.index(b"IDAT") + 4: pixels.index(b"IEND") - 8])
    assert size == (16, 16) and not any(data)
    background = [round(float(x) * 255) for x in re.search(r"boot_splash/bg_color=Color\((.+), 1\)", project).group(1).split(",")]
    stage = re.search(r"const BG := Color8\((\d+), (\d+), (\d+)\)", (GODOT / "scripts" / "draw.gd").read_text(encoding="utf-8"))
    assert background == [int(x) for x in stage.groups()]
