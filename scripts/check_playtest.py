"""Fail when the test-play bot's report shows the game judging wrongly (used by CI).

    python scripts/check_playtest.py report.json [instrument] [skills, e.g. perfect,good,bad]

With an instrument and skills given, every one of those runs must be in the report.

Rules, per instrument:
  perfect  every note recognised (95% for heard instruments: CI's virtual machines are noisy), not failed
  good     at least 90% recognised; skipped or wrong notes credited at most once (a stray can land)
  bad      with the fail meter on, the song is failed before the end
"""
from __future__ import annotations

import json
import sys


def problems(report: dict) -> list[str]:
    out = []
    for key, r in report.items():
        if key.startswith("tune-"):
            if abs(r["measured_ms"] - r["injected_ms"]) > 60 or r["under_5_readings"]:
                out.append(f"{key}: Tune measured {r['measured_ms']} ms for a {r['injected_ms']} ms delay")
            continue
        name, skill = key.split("/")
        c = r["counts"]
        credited = c["judged_hit_of_intended_miss"] + c["judged_hit_of_wrong"]
        heard = name in ("guitar", "bass", "vocals")
        if skill == "perfect":
            if r["recognised_%"] < (95.0 if heard else 100.0):
                out.append(f"{key}: only {r['recognised_%']}% of a perfect run recognised")
            if r["failed"]:
                out.append(f"{key}: a perfect run was failed")
        if skill == "good":
            if r["recognised_%"] < 90.0:
                out.append(f"{key}: only {r['recognised_%']}% recognised")
            if credited > 1:
                out.append(f"{key}: {credited} skipped or wrong notes were counted as hits")
        if skill == "bad" and r.get("fail_mode", "off") != "off" and not r["failed"]:
            out.append(f"{key}: a mostly-missing run got through with failing on")
    return out


def main() -> int:
    report = json.load(open(sys.argv[1], encoding="utf-8"))
    found = problems(report)
    if len(sys.argv) > 3:
        for skill in sys.argv[3].split(","):
            if f"{sys.argv[2]}/{skill}" not in report:
                found.append(f"{sys.argv[2]}/{skill}: missing from the report (the bot stopped)")
    for key, r in sorted(report.items()):
        if not key.startswith("tune-"):
            print(f"{key:20s} recognised {r['recognised_%']:5.1f}%  accuracy {r['accuracy_%']:5.1f}%  "
                  f"{'failed at %.0f%%' % r['failed_at_%'] if r['failed'] else 'finished'}")
    for p in found:
        print("PROBLEM:", p)
    if not report:
        print("PROBLEM: empty report (the bot didn't run)")
        return 1
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
