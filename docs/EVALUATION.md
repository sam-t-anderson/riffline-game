# Measuring the analyser

`riffline evaluate` runs the real analysis pipeline on recordings with known
ground truth and scores every task, so each change to the engine can be
measured instead of guessed:

```bash
pip install -e ".[eval,separation,transcription]"
riffline evaluate guitarset /data/guitarset --per-genre 12 --out run.json
riffline evaluate all /data --out after.json --compare before.json   # shows the change per metric
```

Separated stems are cached between runs (`--cache`), so only the first run of a
recording pays for Demucs.

## Metrics

Standard metrics from [mir_eval](https://github.com/craffel/mir_eval) (MIT), so
the numbers compare with published research:

| Metric | What it measures |
|---|---|
| `beat_f`, `downbeat_f` | Beat and bar-start F-measure (±70 ms) |
| `tempo_acc1`, `tempo_acc2` | Tempo within 4 %; Acc2 also accepts double/half/triple/third |
| `key_weighted`, `key_exact` | MIREX key score (close keys get part marks) and exact matches |
| `chord_root`, `chord_majmin`, `chord_sevenths` | Share of the song's duration with the right chord, at three levels of detail |
| `<instrument>_f` | Note onset F1 (±50 ms, right pitch) for bass, guitar, keys |
| `<instrument>_octave_free_f` | The same, ignoring octave |
| `drums_<group>_f` | Drum onset F1 (±50 ms) for kick, snare, hi-hat, toms, cymbals |
| `*_game` | The game's view: right note or drum within the "good" hit window (±140 ms) |

## Datasets

All are downloaded separately (nothing here ships with the game). Licences are
those of the official records on Zenodo.

| Dataset | What it tests | Genres | Licence |
|---|---|---|---|
| [GuitarSet](https://zenodo.org/records/3371780) (annotations + mono-mic audio, 0.7 GB) | Chords, key, beats, tempo, guitar notes | Rock, singer-songwriter, bossa nova, jazz, funk | CC BY 4.0 |
| [BabySlakh](https://zenodo.org/records/4603870) (0.9 GB) | Bass, piano, guitar and drum notes; beats | Synthesized pop/rock | CC BY 4.0 |
| [Tiny AAM](https://zenodo.org/records/6771120) (0.2 GB) | Everything, including chords and key | Synthesized | CC BY 4.0 |
| [STAR Drums preview](https://zenodo.org/records/15690078) (0.1 GB) | Drums in real mixes, 18 classes | Mixed | Code BSD-3; most audio CC BY-NC(-SA): local measurement only |
| [Guitar-TECHS](https://zenodo.org/records/14963133) music excerpts (0.1 GB) | Electric guitar notes | Rock | CC BY 4.0 |
| [Schubert Winterreise](https://zenodo.org/records/10839767) (0.5 GB) | Chords, key, bars | Classical | CC BY 3.0 |
| [BRID](https://zenodo.org/records/14051323) (0.9 GB) | Beats, tempo | Samba styles | CC BY 4.0 |
| [Candombe](https://zenodo.org/records/6533068) (0.7 GB) | Beats, bars | Afro-Uruguayan | CC BY 4.0 |

Unpack each into its own folder under one root (`/data/guitarset`, ...) to run
`riffline evaluate all /data`. The built-in demo song can be measured too:
`python scripts/make_demo_song.py /data/demo/song` then `riffline evaluate demo /data/demo`.

No openly licensed, annotated full-band recordings exist for metal, hip-hop,
electronic, R&B/soul, country or reggae. For those, the songs you own can be
checked against published chord charts and tabs (chord names only), as was done
for the first three test songs.

## Results (December 2026)

"Before" is the analyser with its built-in methods; "after" adds the models chosen in this
round, each kept only because it scored better: Beat This! (beats and downbeats, MIT),
lv-chordia (chords, MIT), Transkun (piano, MIT), pyin for bass, tuned basic-pitch settings
for guitar, and our own drum model (trained on the Groove MIDI Dataset and StemGMD single
hits, both CC BY 4.0; `scripts/train_drums.py`). F-measures in %.

| Dataset (recordings) | Beats | Downbeats | Chords (maj/min) | Notes |
|---|---|---|---|---|
| Tiny AAM (20) | 70.8 → 94.6 | 65.6 → 94.1 | 79.3 → 94.6 | bass 34.0 → 57.0 |
| Candombe (10) | 35.6 → 100 | 3.9 → 100 | | |
| BRID (15) | 82.0 → 92.0 | 28.2 → 45.7 | | |
| Schubert Winterreise (12) | | 11.1 → 69.2 | 60.4 → 76.4 | |
| GuitarSet (40) | 46.4 → 77.2 | 23.9 → 62.0 | 44.2 → 43.4 | guitar 73.2 → 78.0 |
| Guitar-TECHS (12) | | | | guitar 53.8 → 61.2 |
| BabySlakh (20) | 66.1 → 79.5 | 52.0 → 67.6 | | keys 32.8 → 37.2, bass (any octave) 47.6 → 56.4 |

Drums, built-in detector → drum model:

| Dataset | Kick | Snare | Hi-hat | Toms | Cymbals |
|---|---|---|---|---|---|
| STAR Drums (4, real mixes) | 98.1 → 98.0 | 56.3 → 83.1 | 71.3 → 79.1 | 0 → 56.7 | 33.5 → 61.1 |
| Tiny AAM (20) | 96.4 → 95.8 | 61.5 → 88.1 | 67.3 → 77.6 | 0 → 68.6 | 35.4 → 26.4 |
| BabySlakh (20) | 88.5 → 89.3 | 57.2 → 76.6 | 51.7 → 38.5 | 0 → 30.2 | 10.6 → 17.1 |

Still weak: chords on solo guitar (GuitarSet: the chord model is trained on full mixes, and
sevenths dropped 11 points), keys and guitar notes inside full mixes, hi-hats on BabySlakh,
and downbeats in Brazilian samba (BRID). BabySlakh's exact-octave bass score is 0 because its
references sit an octave from the sounding bass; the any-octave score is the one to read.

### Tried and not kept

* **Template chords on solo recordings** (GuitarSet, 40): sevenths 28.8 → 37.6 but
  maj/min 43.4 → 41.8 and roots 45.2 → 42.9. The sevenths gain came only from no longer
  guessing extensions wrongly (the templates output plain triads); for players the root
  and triad matter more, so the chord model stays. Adding the templates' sevenths onto
  the model's triads changed nothing: on solo guitar the templates rarely name a seventh.
* **Key from chords as well as notes** (each key scored by how its chords fit, weighted by
  time, with V -> I cadences): exact key unchanged on GuitarSet (52.5) and Tiny AAM (45.0),
  weighted +1.8 and -1.5. On Wake Me Up (Bm G D A) both still say D major: vi-IV-I-V reads
  as D major on chords as much as on notes. Not kept.
* **Double-time beats**, kept: above 170 BPM every other beat is dropped, keeping the half on
  the bar starts (Zedd's Clarity: 250 -> 125 BPM).
* **Hybrid hi-hats** (`--drums hybrid`: the drum model plus the band-onset detector's
  hi-hats where the model has none within 40 ms): STAR real mixes hi-hat 79.1 -> 81.4, Tiny
  AAM 77.6 -> 74.9, other pieces unchanged. Kept as an option, not the default. Retraining
  on E-GMD (90 GB) wasn't possible on the disk available.
