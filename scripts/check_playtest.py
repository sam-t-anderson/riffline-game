"""Fail when the test-play bot's report shows the game judging wrongly (used by CI).

    python scripts/check_playtest.py report.json [instrument] [skills, e.g. perfect,good,bad]

With an instrument and skills given, every one of those runs must be in the report.

A band run (instrument "band:keys+drums+pads") needs every player's report: each hits all of
their own notes, and none of the six sent from an input nobody listens to.

Rules, per instrument:
  perfect  every note recognised (95% for heard instruments: CI's virtual machines are noisy), not failed
  good     at least 90% recognised; skipped or wrong notes credited at most once (a stray can land)
  bad      with the fail meter on, the song is failed before the end
  silent   nobody plays (but the song may come out of loudspeakers): at most one note in ten counts

--slow, for a simulated phone: where the game gets under 20 pictures a second, the bot's own notes are too late to
judge anything by, so a good run only has to have a third of them recognised. Its sound has gaps as well, and
after each one the note that sounds seems to start again: where it's fast enough, a good run of a heard instrument
needs 80%, with at most two skipped or wrong notes credited. Everything else counts as usual.
"""
from __future__ import annotations

import json
import sys


SLOW = 50.0  # ms a picture


def too_slow(r: dict) -> bool:
    return r.get("frame_ms", {}).get("median", 0.0) > SLOW


def problems(report: dict, slow: bool = False) -> list[str]:
    out = []
    for key, r in report.items():
        if key.startswith("band:"):
            if r["hit"] != r["expected_hits"] or r["decoys_counted"]:
                out.append(f"{key} ({r['play_as']}): {r['hit']} of {r['targets']} hit, {r['expected_hits']} expected; "
                           f"{r['decoys_counted']} notes from nobody's input counted")
            if not r["results_shown"]:
                out.append(f"{key}: the band results never showed")
            continue
        if key.startswith("tune-"):
            if abs(r["measured_ms"] - r["injected_ms"]) > (25 if key.endswith("-alone") else 60) or r["under_5_readings"]:
                out.append(f"{key}: Tune measured {r['measured_ms']} ms for a {r['injected_ms']} ms delay")
            continue
        name, skill = key.split("/")
        c = r["counts"]
        credited = c["judged_hit_of_intended_miss"] + c["judged_hit_of_wrong"]
        heard = name.split("-")[0] in ("guitar", "bass", "vocals") and not name.endswith("-buttons")
        legato = r.get("legato")
        if legato and skill == "perfect" and legato["hit"] < 0.9 * legato["intended"]:
            out.append(f"{key}: only {legato['hit']} of {legato['intended']} hammer-ons, pull-offs and slides recognised")
        rap = r.get("rap")
        if rap and skill == "perfect" and rap["timed"] < 0.9 * rap["intended"]:
            out.append(f"{key}: only {rap['timed']} of {rap['intended']} rapped syllables heard in time")
        back = r.get("listen_back_ms") or {}
        # The silent audio driver moves sound in 93 ms blocks, so a recording can sit this far off there.
        if back.get("n", 0) >= 20 and abs(back["median"]) > (60 if heard else 20):
            out.append(f"{key}: listening back is {back['median']} ms off")
        if skill == "perfect":
            if r["recognised_%"] < (95.0 if heard else 100.0):
                out.append(f"{key}: only {r['recognised_%']}% of a perfect run recognised")
            if r["failed"]:
                out.append(f"{key}: a perfect run was failed")
        if skill == "good" and slow and too_slow(r):
            if r["recognised_%"] < 100.0 / 3.0:
                out.append(f"{key}: only {r['recognised_%']}% recognised, even for {r['frame_ms']['median']:.0f} ms a picture")
        elif skill == "good":
            if r["recognised_%"] < (80.0 if name.endswith("-late") or (slow and heard) else 90.0):  # (a few notes go by before it's known how late)
                out.append(f"{key}: only {r['recognised_%']}% recognised")
            if credited > (2 if name.endswith("-late") or (slow and heard) else 1):  # (until it's known how late, a voice sounds into the next note)
                out.append(f"{key}: {credited} skipped or wrong notes were counted as hits")
            timing = r.get("timing_ms", {})
            if name.endswith("-late") and timing.get("n", 0) >= 10 and abs(timing["mean"]) > 40.0:
                out.append(f"{key}: notes judged {timing['mean']:+.0f} ms off on average: the delay found isn't the room's")
        if skill == "silent" and credited > 0.1 * c["intended_misses"]:
            out.append(f"{key}: {credited} notes counted although nobody played")
        if skill == "bad" and r.get("fail_mode", "off") != "off" and not r["failed"]:
            out.append(f"{key}: a mostly-missing run got through with failing on")
    return out


def main() -> int:
    slow = "--slow" in sys.argv
    if slow:
        sys.argv.remove("--slow")
    report = json.load(open(sys.argv[1], encoding="utf-8"))
    found = problems(report, slow)
    if len(sys.argv) > 2 and sys.argv[2].startswith("band:"):
        players = sys.argv[2][len("band:"):].split("+")
        for i in range(len(players)):
            if f"{sys.argv[2]}/player{i + 1}" not in report:
                found.append(f"{sys.argv[2]}/player{i + 1}: missing from the report (the bot stopped)")
    elif len(sys.argv) > 3:
        for skill in sys.argv[3].split(","):
            if f"{sys.argv[2]}/{skill}" not in report and sys.argv[2] not in report:  # (Tune has no skill)
                found.append(f"{sys.argv[2]}/{skill}: missing from the report (the bot stopped)")
    for key, r in sorted(report.items()):
        if key.startswith("band:"):
            print(f"{key:28s} {r['play_as']:7s} {r['hit']} of {r['targets']} hit ({r['expected_hits']} expected)")
        elif not key.startswith("tune-"):
            print(f"{key:20s} recognised {r['recognised_%']:5.1f}%  accuracy {r['accuracy_%']:5.1f}%  "
                  f"{'failed at %.0f%%' % r['failed_at_%'] if r['failed'] else 'finished'}"
                  + (f"  ({r['frame_ms']['median']:.0f} ms a picture: too slow to judge the timing)" if slow and too_slow(r) else ""))
    for p in found:
        print("PROBLEM:", p)
    if not report:
        print("PROBLEM: empty report (the bot didn't run)")
        return 1
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
