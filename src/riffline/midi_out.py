"""`riffline midi-out`: a tiny MIDI output bridge for the Godot game, which can read
MIDI but not send it (needed to light a Launchpad's pads).

It reads commands from standard input, one per line, and answers on standard output:

    ports                 list output ports            -> "port <name>" lines, then "end"
    open <regex>          open the first match         -> "opened <name>" or "none"
    send <hex> <hex> ...  send one raw MIDI message (note-on, CC, SysEx) to the open port
    quit                  close and exit (so does end of input)
"""

from __future__ import annotations

import re
import sys


def main() -> int:
    try:
        import rtmidi
    except ImportError:
        print("error python-rtmidi is not installed", flush=True)
        return 1
    out = None
    for line in sys.stdin:
        cmd, _, rest = line.strip().partition(" ")
        try:
            if cmd == "ports":
                probe = rtmidi.MidiOut()
                for name in probe.get_ports():
                    print(f"port {name}")
                probe.delete()
                print("end", flush=True)
            elif cmd == "open":
                probe = rtmidi.MidiOut()
                names = probe.get_ports()
                matches = [n for n in names if re.search(rest, n, re.I)]
                # Novation devices expose a second "DAW" port; the plain one takes LED messages.
                pick = next((n for n in matches if "daw" not in n.lower()), matches[0] if matches else None)
                if out is not None:
                    out.close_port()
                    out = None
                if pick is None:
                    probe.delete()
                    print("none", flush=True)
                else:
                    probe.open_port(names.index(pick))
                    out = probe
                    print(f"opened {pick}", flush=True)
            elif cmd == "send" and out is not None:
                out.send_message([int(b, 16) & 0xFF for b in rest.split()])
            elif cmd == "quit":
                break
        except Exception as e:  # keep the bridge alive whatever one message does
            print(f"error {e}", flush=True)
    if out is not None:
        out.close_port()
    return 0
