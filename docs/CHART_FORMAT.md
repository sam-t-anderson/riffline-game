# Chart format (version 1)

A song folder written by the engine:

```
my-song/
  chart.json        the chart (this document)
  mix.ogg           full mix, always playable in the app
  stems/            present only when source separation ran
    drums.ogg  bass.ogg  guitar.ogg  piano.ogg  vocals.ogg  other.ogg
```

All times are **seconds from the start of the audio**, durations are seconds,
pitches are **MIDI note numbers** (60 = middle C, 40 = low E on a guitar).

```jsonc
{
  "format": "riffline-chart",
  "version": 1,
  "song": {
    "title": "Song title",          // from file tags, else the file name
    "artist": "",
    "album": "",
    "durationSec": 213.4,
    "sourceFile": "song.flac"        // file name only, never a full path
  },
  "analysis": {
    "engineVersion": "0.1.8",
    "createdAt": "2026-12-15T12:00:00Z",
    "separation": "demucs:htdemucs_6s",   // or "hpss" (built-in fallback)
    "transcription": { "bass": "pyin", "guitar": "basic-pitch", "keys": "chords" }
  },
  "audio": {
    "mix": "mix.ogg",
    "stems": { "bass": "stems/bass.ogg" },  // instrument id → file; may be empty
    "loudness": { "lufs": -9.3, "peakDb": -0.2 }  // of the mix (ITU-R BS.1770-4); optional
  },
  "tempo": {
    "bpm": 120.0,
    "beats": [0.52, 1.02, 1.52],       // every detected beat (they follow tempo changes)
    "downbeats": [0.52, 2.52],         // first beat of each bar; bars may differ in length
    "beatsPerBar": 4                   // the most common bar length (3 for a waltz)
  },
  "sections": [ { "name": "Verse 1", "start": 0.52, "end": 8.52, "bars": [1, 4] } ],
  "key": {
    "tonic": "E", "mode": "minor", "name": "E minor",
    "confidence": 0.81,                // 0–1, gap between best and runner-up
    "alternatives": [ { "name": "G major", "score": 0.77 } ],
    "basis": "phrase starts"           // optional: set when the relative key was
                                       // chosen because phrases start on its tonic
  },
  "reference": { "a4Hz": 438.2, "offsetCents": -7.1 },
  "tracks": {
    "guitar": {
      "instrument": "guitar",
      "tuning": {
        "id": "drop-d", "name": "Drop D",
        "strings": [38, 45, 50, 55, 59, 64],   // lowest string first
        "confidence": 0.74,
        "alternatives": [                       // other tunings the part can be played in
          { "id": "e-standard", "name": "E Standard", "strings": [40, 45, 50, 55, 59, 64],
            "octaveShifted": 3 }                // notes moved up an octave to fit
        ]
      },
      "source": "basic-pitch",                  // or "chords" when only chords were found
      "notes": [
        { "t": 1.02, "d": 0.24, "midi": 50, "vel": 0.8, "string": 2, "fret": 0, "diff": 1,
          "alt": { "e-standard": [2, 0, 50] } }   // [string, fret, midi] per alternative
      ],
      "chords": [
        { "t": 1.02, "d": 2.0, "name": "D5", "root": "D", "quality": "5",
          "midi": [38, 45, 50], "frets": [0, 0, 0, null, null, null], "diff": 1,
          "alt": { "e-standard": { "frets": [null, 0, 0, 2, null, null], "midi": [45, 50, 57] } } }
      ]
    },
    "bass":  { "instrument": "bass",  "tuning": { }, "notes": [ ], "chords": [ ] },
    "keys":  { "instrument": "keys",  "range": [36, 96], "notes": [ ], "chords": [ ] },
    "drums": {
      "instrument": "drums",
      "notes": [ { "t": 1.02, "piece": "kick", "midi": 36, "vel": 0.9, "diff": 1 } ]
    }
  }
}
```

## Fields

* `string` — 0 is the lowest-pitched string (low E in standard tuning).
* `fret` — 0 is open. In `chords[].frets`, `null` means the string is not played.
* `diff` — the lowest difficulty (1 = easy … 4 = expert) that includes this note.
  The app shows a note when `diff <= selected difficulty`; 5 is in none of them.
  The analyser only writes a first guess: on the beat, eighths, sixteenths, the
  rest. The game chooses better when it opens a song (docs/ARCHITECTURE.md,
  "Levels that hands can play").
* `levels` (on the chart itself) — 2 when every `diff` is as it should be, and the
  game leaves them and the notes' times alone. Add it to charts written by hand.
* `own` — true on a note the player added, or chose the difficulty of, in the chart
  editor: the game never changes its `diff`.
* `piece` (drums) — one of `kick`, `snare`, `hihat`, `hihat-open`, `hihat-pedal`,
  `tom1`, `tom2`, `tom3`, `crash`, `ride`.
* `keys.range` — the pitch range the part was transcribed in (the full piano,
  21–108). Notes keep their real pitch; the game moves them by octaves to fit the
  player's keyboard (25 to 88 keys).
* `tuning.alternatives` / `alt` — optional. The tuning in `tuning` is what the
  recording uses; alternatives (a common standard tuning, or the runner-up) let a
  player keep their guitar as it is. Every note and chord then carries its
  position in each alternative under `alt`, so the game never re-fingers a part.
  A note with no entry for an alternative is left out when playing in it. One with no
  `alt` at all (added in the chart editor) is placed by the game.
* `notes[].tech` (guitar and bass, optional): `"hammer"`, `"pull"` or `"slide"` for a note
  played with the fretting hand from the one before it (no pick attack: the game judges it
  by its pitch), or `"bend"` with `notes[].bend` its size in semitones (0.5 steps). A
  bend's note is the fretted pitch; it lasts until the string is released. `"harmonic"`
  is a natural harmonic: `fret` is where the string is touched, `midi` what sounds.
* `vocals.notes[].vib`, `from`, `to` (optional): how a note is sung. `vib` is vibrato (semitones either
  way), `from` where the voice slides into the note from and `to` where it falls to at the end (both in
  semitones from the note). They're drawn, not scored.
* `tempo.beatsPerBar` is the song's usual meter (in quarter-note beats: 3 or 4 from
  the built-in analysis, 2–7 when a neural tracker finds the bars). A bar of another
  length (a 2/4 bar in a 4/4 song) is simply a shorter gap between downbeats; MIDI and
  MusicXML export write a time signature wherever the bar length changes.
* `sections[].name` is the part of the song (Intro, Verse 1, Pre-chorus 1, Chorus 1,
  Bridge, Outro; "(part 2)" when a part longer than eight bars is split) when the
  analyser finds repeated parts, else "Bars 1–4". `bars` gives the first and last bar
  (1-based); older charts may not have it.
* A track can have notes, chords or both. With only chords, the app plays chord
  gems: strum the shape on guitar, press the triad on keys. With both, the chords
  only name what the notes make, except the ones with `"strum": true`. Once any chord
  has `strum`, just those are played (the chart editor writes it).

## Optional sections (added in 0.2; older readers ignore them)

```jsonc
"analysis": { "beats": "beat-this", "chords": "lv-chordia", "edited": true },   // which methods made it; fixed by hand
             // "failed": ["transkun"] lists trained models that broke, when their part was done the built-in way
"sections": [ { "name": "Bars 1–4", "start": 0.52, "end": 8.52,
                "confidence": { "chords": 0.92, "guitar": 0.81, "drums": 0.55 },  // 0–1, how sure the analyser is
                "unsure": ["drums"] } ],                                            // parts worth checking here
"pads": {                                    // the song's own pad kit (finger drumming)
  "grid": [8, 8],
  "sounds": [ { "id": "drums-00", "group": "drums", "key": "kick", "label": "Kick",
                "pad": [0, 0],               // [row from the bottom, column]
                "color": "#ff8a3d", "file": "pads/drums-00.ogg" } ],
  "notes": [ { "t": 1.02, "pad": "drums-00", "diff": 1 } ]   // presses at the same moment form a combination
},
"background": { "file": "background.ogv", "kind": "video" },  // or "background.png", "image"
"tracks": { "vocals": {                      // the sung melody (from the separated vocals) and lyrics
  "instrument": "vocals", "source": "pyin",
  "notes":  [ { "t": 2.40, "d": 0.55, "midi": 69, "vel": 0.8, "diff": 1 } ],
  "harmony": [ { "t": 9.10, "d": 0.80, "midi": 73, "vel": 0.6, "diff": 1 } ],  // a second voice, where one sings along
  "voices": 2,                               // how many were found (1: looked for, none there); optional
  "listener": 3,                             // which version of the analyser heard the tune and the rap; optional (older: 1)
  "spoken": [ { "t": 31.2, "d": 0.14, "vel": 0.7 } ],  // rapped or spoken syllables (no pitch); optional
  "lyrics": [ { "t": 2.40, "d": 0.55, "text": "First", "line": 0 } ],    // each word, and its lyric line
  "lyricsSource": "lrc file",                // lrc file | text file | the file's tags | provided | heard in the vocals
  "lyricsTimed": true,                       // they came with times, which stay when a word is corrected; optional
  "heard": [ [2.4, "First"] ]                // the words the analyser heard, to line other lyrics up with; optional
} }
```

* `tracks.vocals.notes` — every note is in every difficulty: easier levels accept a
  wider pitch (2, 1.25, 0.8, 0.5 semitones) instead of dropping notes. A word sung
  over several notes spans them (`d`).
* `tracks.vocals.spoken` — each syllable of a rapped or spoken phrase, where the vocals have
  a rhythm but no melody. `notes` and `spoken` never overlap.
* Lyrics are the player's own (a file beside the song, its tags, or pasted in); the
  engine never fetches them. They can also come with a MIDI file or score (`lyricsSource`
  is then `MIDI file`, `sheet music` or `Guitar Pro tab`). `riffline lyrics <song folder> <file>` adds or replaces
  them. A song pack leaves them out unless its owner includes the audio (`heard` as well).
* Lyrics without times take them from the words heard in the vocals (`heard`, faster-whisper), matched with the text
  in order; words that weren't heard as written go between those, over the sung notes.

* `pads.notes[].diff` — 1 kick and snare, 2 the rest of the kit, 3 adds bass notes,
  4 adds chord stabs. Sounds are cut from the song's own stems by the engine.
* `sections[].unsure` — parts whose confidence is below 0.6. Confidence comes from
  two chord methods agreeing, notes fitting the chords, and clear drum hits.
* A song folder fixed in the game's chart editor, or given the notes of a file, keeps the
  analyser's version as `chart.original.json`.
* `chart.json.bak` is the chart as it was saved the time before, `chart.draft.json` fixes that aren't saved yet, and
  `chart.damaged-<when>.json` one that couldn't be read. None of them goes into a song pack.
* Files named in a chart (`audio`, `background`, `pads.sounds`) are in the song's folder; others are ignored.
* What has the wrong form is left out, a single note if need be, and the rest is used (`chart_shape.gd`).
* `analysis.from` — parts whose notes came from a MIDI file or score (`riffline notes <file>
  <song folder> --use guitar=2`): `{ "guitar": { "file": "song.mid", "part": "Lead" } }`. Their
  `source` is `MIDI file`, `sheet music` or `Guitar Pro tab`. `analysis.separation` is `played by Riffline` when there
  was no recording.
* `tuning.id` is `file` for a tab in a tuning Riffline has no name for; `strings` can then be four
  to eight long, and `name` lists their notes. Also for one with a capo ("E Standard, capo 3"):
  `tuning.capo` is its fret, `strings` how they sound with it on and `named` without; frets count from it.
* `cover.jpg` beside the chart (optional) is the album's cover.
* A song pack (`.riffline`) is a zip of the song folder; the audio (`mix.ogg`,
  `stems/`), lyrics and cover are included only if its owner chose to.

## Compatibility

Readers ignore unknown fields. A change that breaks old readers increases
`version`.
