import json

import pytest

from riffline.engine.files import write_json


def test_written_whole_or_not_at_all(tmp_path, monkeypatch):
    path = tmp_path / "chart.json"
    write_json(path, {"song": {"title": "夜明け"}})
    assert json.loads(path.read_text(encoding="utf-8"))["song"]["title"] == "夜明け"

    def full(*_args, **_more):
        raise OSError(28, "No space left on device")

    monkeypatch.setattr("riffline.engine.files.os.fsync", full)
    with pytest.raises(OSError, match="No space left"):
        write_json(path, {"song": {"title": "Another"}})
    assert json.loads(path.read_text(encoding="utf-8"))["song"]["title"] == "夜明け"
    assert [p.name for p in tmp_path.iterdir()] == ["chart.json"]


def test_waits_for_whoever_has_the_file_open(tmp_path, monkeypatch):
    import os

    path, replace, tries = tmp_path / "chart.json", os.replace, []

    def busy(a, b):
        tries.append(1)
        if len(tries) < 3:
            raise PermissionError(13, "in use")
        replace(a, b)

    monkeypatch.setattr("riffline.engine.files.os.replace", busy)
    write_json(path, [1, 2])
    assert json.loads(path.read_text(encoding="utf-8")) == [1, 2] and len(tries) == 3
