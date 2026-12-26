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
hits, both CC BY 4.0; `scripts/train_drums.py`; trained again since, see "The drum detector trained again"
below). F-measures in %.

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

Still weak: keys and guitar notes inside full mixes (better since: "Guitar and keys in full mixes" below), and downbeats in
Brazilian samba (BRID). GuitarSet's chords and bars looked weak too, but those 40 recordings were half
single melody lines: on a guitar strumming or picking chords alone both are good (see "A guitar alone" below). BabySlakh's exact-octave bass score is 0 because its
references sit an octave from the sounding bass; the any-octave score is the one to read.

### Hi-hats in full mixes (December 2026)

On BabySlakh the drum model found under a third of the hi-hats. Its hi-hat thresholds (0.7, chosen when it was
trained, on drum recordings) were too strict for the fainter hi-hats in drums separated from a full mix: what it
called a hi-hat was mostly right (precision 74), but it missed most (recall 30). The thresholds went down to 0.4 (0.5
since real mixes were measured, below). Hi-hat F1, the drum model's hits taken from each song's separated drums (the same as
the whole analysis gives: 37.6 both ways, before):

| Hi-hat threshold | BabySlakh (19 with hi-hats) | precision | recall | ±140 ms (the game's) | demo song |
|---|---|---|---|---|---|
| 0.7 (before) | 37.6 | 74.0 | 30.0 | 38.8 | 94 |
| 0.5 | 57.9 | 68.6 | 55.0 | 60.2 | 93 |
| **0.4** | **62.3** | **66.0** | **65.0** | **65.3** | **92** |
| 0.3 | 64.7 | 62.4 | 75.8 | 68.4 | 90 |
| 0.25 | 64.8 | 60.1 | 79.2 | 68.4 | |
| hybrid (model + band hi-hats) | 59.3 | 70.1 | 55.9 | 61.2 | |

Chosen on one half of BabySlakh and scored on the other, the best threshold was 0.25 or 0.3 both ways (35.6 → 65.2
and 39.8 → 63.8). 0.4 is the more careful choice: most of the gain, a little more precision, and the demo song's
clean mix (where the extra hits are wrong ones) gives up 2 rather than 4. Kick, snare, toms and cymbals don't change.
Retraining the model on full mixes would need its training data again.

### Hi-hats and cymbals in real mixes (December 2026)

STAR Drums' preview has four songs whose other instruments are real recordings, Tiny AAM 20 songs put together from
sampled instruments (19 with drums). In both, most of what was wrong with the cymbals was one mistake: the model takes a
ride for a hi-hat. A song whose drummer keeps time on the ride had hundreds of hi-hats nobody plays, and next to no ride.

Two things tell them apart, and only over a passage, not hit by hit: how much the model thinks of a ride at all, and
how the sound over 7 kHz rings on until the next hit. Now (`drum_model.tell_rides`), where over three seconds both speak
for a ride, the hi-hats there are one. F1 within 50 ms, from the drums separated out of each mix:

| | STAR hi-hat | STAR cymbals | Tiny AAM hi-hat | Tiny AAM cymbals |
|---|---|---|---|---|
| hi-hats from 0.4 (before) | 76.3 | 56.4 | 68.5 | 31.5 |
| hi-hats from 0.5 | 78.2 | 56.4 | 70.7 | 31.5 |
| 0.4, and rides told | 75.8 | 55.0 | 79.3 | 44.7 |
| **0.5, and rides told** | **78.0** | **58.8** | **80.7** | **46.4** |
| 0.5, by the model alone | 76.1 | 54.5 | 77.0 | 44.1 |

* **No song got worse** in its hi-hats, and one in its cymbals (88 → 86); eight of Tiny AAM's 19 gained 5 points or more.
* **How sure this is.** The settings were chosen with both sets in view, and a wide range around them does about as well.
  Settings chosen on Tiny AAM alone go further (hi-hat 81.6, cymbals 56.3) but spoil the one STAR song with a ride in it
  (cymbals over the four songs 56.4 → 41.5): real drums have open hi-hats that ring as well. The ones kept are the most
  that helps both.
* **0.5 rather than 0.4** costs BabySlakh's hi-hats (62.3 → 57.9, rides not told; it wasn't on the machine any more) and
  the demo song's gain one. BabySlakh is played by a sampler from MIDI; the real mixes decided.
* **Still weak:** crashes among other cymbals, and a hi-hat and a ride played at once. Two more things were tried for the
  crashes and not kept: weighing the model's own answers with how a hit rings on and how loud it is (no better than the
  model alone), and settling crash against ride over a passage, as for hi-hats (crash F1 on BabySlakh 23.5 → 23.8 at best,
  STAR's 66.7 unchanged).

### The drum detector trained again (December 2026)

What the detector hears in a game are drums that were separated from a full song, and it had learned from drums alone.
Its training data has next to no crashes either: the Groove MIDI drummers hit one in 500 hits. So their performances now
also play in made-up songs (`scripts/drum_mixes.py`): crashes added where a drummer would hit one, StemGMD's acoustic kits,
GuitarSet's guitars and a made-up bass and keys beside them, and the drums separated again by Demucs. Two more networks
learned from those, and the detector is the mean of the three, today's older one included: they are wrong about
different hits. What's easily confused is now decided in two steps: whether any cymbal (or any tom) was hit, then which.

F1 within 50 ms, mean over the songs that have the piece, from the drums separated out of each mix. None of these songs
were trained on:

| | STAR (4) | Tiny AAM (19) | BabySlakh (20) | all songs | all hits together |
|---|---|---|---|---|---|
| Kick | 97.9 → 98.6 | 96.4 → 97.5 | 89.4 → 90.3 | 93.3 → 94.3 | 91.4 → 92.3 |
| Snare | 80.9 → 89.1 | 88.5 → 91.2 | 76.8 → 81.1 | 82.3 → 86.3 | 81.9 → 85.9 |
| Hi-hat | 81.5 → 84.1 | 79.9 → 82.3 | 56.9 → 61.8 | 69.4 → 73.0 | 71.1 → 76.7 |
| Toms | 51.5 → 79.0 | 72.9 → 84.9 | 29.8 → 39.6 | 52.0 → 64.4 | 51.0 → 57.1 |
| Cymbals (crash or ride) | 59.1 → 70.2 | 47.0 → 72.0 | 17.1 → 23.3 | 31.5 → 45.6 | 38.3 → 53.8 |
| Crash | 66.7 → 80.0 (one song, 3 hits) | | 23.5 → 26.8 | 25.5 → 29.4 | 21.6 → 24.5 |
| Ride | 51.9 → 43.0 (one song, 41 hits) | 41.8 → 63.8 | 6.4 → 26.9 | 27.0 → 47.3 | 37.6 → 64.6 |

* **Not every song gained.** Snares got better in 25 songs and worse in 6, toms 26 and 6, cymbals 24 and 8, crashes 10
  and 5, hi-hats 22 and 1, rides 21 and 1. The one real mix with a ride in it finds as many of its ride hits as before, and
  has more that nobody played.
* **Crashes are still the weakest piece.** In BabySlakh, 18 of 100 are found (14 before) and 37 of 100 heard are right (50
  before). Its cymbals are a sampler's, in recordings without anything over 8 kHz, where a crash looks much like any
  other noise.
* **How sure this is.** Which networks to join, the two-step decision and the limits for hi-hats (0.4) and rides (0.35)
  were chosen with these songs in view; the other limits come from the training's own validation songs. With only the
  validation's limits (0.55 and 0.6), hi-hats over all songs come to 69.1 and rides to 43.4: BabySlakh's hi-hats fall to
  51.6 and Tiny AAM's rise to 84.1.
* **One network alone wasn't better everywhere.** The first new one lost snares on Tiny AAM and hi-hats and crashes on
  BabySlakh against the old one: its crashes always came with a kick and its songs were 10 to 20 dB louder than separated
  drums are. The third learned from quieter and duller songs with crashes that come alone.

### Guitar and keys in full mixes (December 2026)

Separating a song leaves some of each instrument in the others' parts, at the right pitch and often at the right time.
Most wrong notes were that, or a note that only rang on and was heard again. Now a note counts when its pitch gets louder
at its start and enough of that pitch is in its own part (`presence.py`, `Struck`). On the guitar one that follows a played
one at the same pitch counts without getting louder: a riff on one string hardly does. The keys have two listeners: the piano
model, and basic-pitch for what it misses (electric pianos above all), which counts when it's plain to see.

Onset F1 (50 ms, exact pitch), mean over the songs that have the part; "made up" is the notes heard, over all songs, where
nobody plays it. BabySlakh has guitar and keys nearly everywhere, so its songs were also mixed again with one of the two
left out.

| | Guitar F1 | precision | recall | made up | Keys F1 | precision | recall | made up |
|---|---|---|---|---|---|---|---|---|
| Tiny AAM (20), before | 43.0 | 36 | 57 | 125 | 30.0 | 33 | 32 | 605 |
| **now** | **49.5** | 49 | 52 | **92** | **37.6** | 49 | 39 | **282** |
| BabySlakh (20), before | 23.3 | 25 | 26 | | 37.8 | 44 | 36 | |
| **now** | **24.3** | 30 | 24 | | **41.0** | 49 | 40 | |
| BabySlakh with a part left out (20), before | 33.3 | 35 | 36 | 4461 | 42.0 | 49 | 39 | 2945 |
| **now** | **35.0** | 40 | 33 | **3273** | **48.5** | 59 | 45 | **1249** |

The demo song's keys (three-note chords under power chords) went from 27 to 41: the guitar's low roots had been taken for them.

* **Not every song got better.** By more than a point within the game's 140 ms: Tiny AAM's guitar 12 better and 1 worse, its
  keys 6 and 2; BabySlakh's guitar 4 and 4, its keys 11 and 5. The guitars gain more in precision than they lose in recall.
* **Riffs on one string.** The first version merged them into long notes: Tiny AAM's guitar has 757 notes struck right after
  one of the same pitch, 381 were found before and 278 with it. Without a rise, 364 of the guitar's 831 notes heard again
  (both sets) were real, but only 31 of 219 of the piano model's. So they count on the guitar (337 of the 381 are kept) and not on the keys.
* **How sure this is.** The limits were chosen with both sets in view and are round numbers. Rules learned from one set
  didn't carry over to the other, so there are none.
* **What's left is mostly the separation.** With BabySlakh's real separate tracks in place of the separated ones, the same
  listeners get 53.6 for guitar and 72.9 for keys.
* Tiny AAM's keys were counted without its "Piano" tracks until now, and its guitar with only one of several; the numbers
  above have them all, "before" too.
* A recording of one instrument is left as it was: nothing leaks into it.

### Whole imports with the full analyser (December 2026)

The datasets above test one stage at a time. This is what came out of the whole thing, separation
included, for the demo song (every true note is known) and three commercial recordings.

**The demo song**, an instrumental: bass 98, drums 93 (kick and snare 100, hi-hat 93, crash 0 of 4). It also
came back with 86 sung notes and 80 guitar notes that nobody plays. Separation always returns every part, and
the faint remains of the others were transcribed as if they were music. Parts that are really there reach
within 20 dB of the song's loud passages, remains stay 30 to 70 dB under, so `engine/presence.py` leaves out
a part that never gets louder than -30 dB and notes under -36 dB. Both counts are now 0.

**Tunes in real singing.** Nobody has written down the true notes of these recordings, so the yardstick is
agreement with a third method (basic-pitch on the separated vocals), counted only where that one is sure
(65 to 124 seconds a song). It shows which version is better, not how good the best one is.

| Share of that time at the same pitch | before | after | "second voice", s: before → after |
|---|---|---|---|
| Wake Me Up | 50 | 86 | 57 → 7 |
| Clarity | 65 | 85 | 70 → 19 |
| Follow You | 49 | 75 | 41 → 12 |

Most of what was wrong came with the harmony finder, which had only been measured on synthesized singers. In
real voices it took overtones for a second singer an octave up, and then replaced notes that were right. Now a
pitch the tracker follows stays if it explains at least 72% of what the best one does, and a second voice may
be at most a sixth (9.6 semitones) away. pYIN's own confidence isn't used for voices: it's low on most real
singing. All three songs also had 154 to 198 syllables of "rap" that is sung; now none do, and 12 of 12
samples of synthesized speech are still heard as speech. On synthesized singers nothing got worse (a harmony
6 dB down is found 98% of the time; one 9 dB down still only about half).

**Bass** agrees with the third method more often as well, with the tracker's threshold at 0.05 instead of 0.2:
Wake Me Up 70 → 78, Clarity 53 → 67, Follow You 64 → 67.

**Twice the same.** Demucs starts at a random moment, so a song imported twice came out slightly different.
It doesn't any more.

### Real singers whose notes are known (December 2026)

`scripts/measure_voices.py` measures the voices against recordings where every singer's notes are known (data for
measuring only, never shipped).

**Harmonies, and three and more voices.** The Cantoría Dataset (zenodo.org/records/5878677, CC BY-NC 4.0) is a vocal
quartet, each singer recorded alone, with a pitch line for each. Its 14 songs (the first minute of each), every singer
alone, every pair, the four trios and the quartet, mixed equally loud, given to the voice finder (`voices.py`, which
follows a tune and at most one more voice) and compared every 10 ms, the reference rounded to the nearest note after
the recording's own tuning:

| Singing at once | mixes | voices found | notes found that are right | both found at once |
|---|---|---|---|---|
| 1 | 56 | 81.1 | 87.9 | |
| 2 | 84 | 60.0 | 79.0 | 30.1 |
| 3 | 56 | 48.5 (at most 67) | 79.2 | |
| 4 | 14 | 40.6 (at most 50) | 80.2 | |

"Right" is counted while anybody sings: notes found in the silences between aren't in it.

By pair, both voices are found 57.6% of the time for soprano and alto, 52.0 alto and tenor, 37.3 soprano and tenor,
23.0 tenor and bass, 10.1 alto and bass, 0.3 soprano and bass. A second voice has to be within a sixth of the tune
(the earlier change, so that overtones aren't taken for a singer), so voices further apart aren't found together,
as meant: in a pop song the harmony is close. Alone: soprano 84, alto 82, tenor 81, bass 77.

**Rap and lyrics by real people.** 29 songs of JamendoLyrics MultiLang (huggingface.co/datasets/jamendolyrics, each under
its own Creative Commons licence; English, French, German, Spanish), every word's start known: the nine hip-hop songs (4,071
words) and 20 sung ones in other styles (4,740 words), analysed whole (separation on the GPU). And 40 solo singers
(vocadito), who don't rap at all.

| of the words | hip-hop, before | now | sung songs, before | now |
|---|---|---|---|---|
| heard as rap (a spoken syllable within 0.15 s) | 41.6% | 46.2% | 8.5% | 6.7% |
| heard as sung notes instead | 35.4% | 31.1% | 65.5% | 67.3% |
| lyrics given as text: placed within 0.3 s | 11.2% | 78.5% | 9.7% | 71.5% |
| ...within 1 s | 30.9% | 90.2% | 23.5% | 89.1% |

"Before" for the lyrics is spreading them over the notes, as it was until they were matched with the words the model hears
(`lyrics.matched`). By song 45 to 92% of the words are within 0.3 s and 59 to 100% within 1 s. The model doesn't hear
quite the same every time: one song had 49% within 0.3 s in one run and 90% in another.

* **Which language it is** was decided by the first half minute of singing. A Spanish song was taken for Swedish that way,
  and 3% of its words were placed within 0.3 s. Now up to four half minutes are asked when the first isn't clear: 53%, and
  all 29 songs' languages are right. Clear ones take no longer.
* **How fast the words come** tells rap from singing over a whole song: 3.3 to 5.7 syllables of the words heard for each
  second of voice in the hip-hop songs, 1.0 to 4.6 in the sung ones. A song with more than three may hold its pitch a
  little longer and still be rap, one with fewer has to glide more; little by little, as the words heard vary. Of the
  solo singers, 5 of 40 still have some of their singing taken for rap, 1.1% of all their time (0.9 before). Chosen on half the songs and measured on the other half, over
  and over, a rule like this finds about 10 points more of the rap (by phrase), with 2 more of the singing mistaken. The
  one kept is the most careful of those that did well. When nobody listens (the lyrics have times), all the song's words
  count nine tenths, as that's how many are heard: 46.1 and 6.5%. They do, too, when the model makes out fewer than that;
  and fewer than 0.8 a second aren't a song's words but, say, a line that names who wrote them, so they say nothing.

By song, rap is heard for 0 to 77% of the words. Two French songs have none: their phrases hold their pitch as long as
singing does (85 to 86% of the time). **That's right**, it turned out: they're rapped on notes. Their held pitches are
within 2 cents of the song's own tuning and in its scale 99% of the time, more in tune than any of the 20 sung songs here;
in an ordinary verse they're 41 cents off and in the scale 56% of the time, as good as anywhere. So there's a tune to
follow, and it's charted as one. Without them, the rap heard in the other seven is 74.7% of the words (by phrase).

Tried, and not kept:

* **Out of tune, so rap:** a phrase may hold its pitch longer in a song whose held pitches don't sit on the notes. In
  songs it wasn't chosen on, 7 points more of the rap and 3 more of the singing mistaken: plenty of singers, and half the
  solo ones, aren't that close to the notes either.

* **Letting a phrase hold its pitch longer and still be rap** in every song (+0.05 to +0.2): rap words heard 51 → 57 to
  74% (by phrase), but of 40 solo singers (vocadito) and Follow You, 6 to 15 rather than 5 had some of their singing taken
  for rap, 3.1 to 12.9% of their time rather than 2.5. A sung song with rap in it is the worse mistake.
* **How fast the words come around each phrase**, rather than in the whole song: 3 points more of the rap on songs it wasn't
  chosen on, 1 more of the singing mistaken, and one song's rap mostly lost.
* **Other ways to listen for the words**: without looking for silences first, with a finer ear for them, and without going by
  the words before. Each was better for some of the eight worst songs and worse for others.
* **Lyrics lines started at the phrase that fits them best**, rather than spread over the whole song: within 1 s 33.4
  → 5.7. Rap hardly pauses, so its "phrases" are long (13 in a song of 518 notes and syllables), and lines put to the
  wrong one are further out than spreading evenly.

**Plain lyrics matched with the words the model hears**, at their easiest: two verses written for it, read by the voices that come with Windows (which say when each word begins) at about four words a second with a
break of 7 s in the middle, mixed over the demo song and separated again:

| words placed | within 0.15 s | 0.3 s | 1 s | furthest |
|---|---|---|---|---|
| spread evenly (as before) | 29 to 40% | 45 to 64% | 96 to 98% | 7.9 s |
| matched | 97 to 98% | 99 to 100% | 100% | 0.4 s |

That's as easy as it gets: a computer speaks clearly and evenly, and the model heard every word but one of each verse. With words
swapped for others, dropped or made up at random, matching still puts 95 to 97% within 0.3 s with 40% of them wrong,
86 to 87% with 60% and 54 to 61% with 80%, where evenly spread is as good. Matches have to be one and a half times as many as the
same words give in the opposite order, which is what chance gives; under that the words are spread evenly.

### Notes from a file (December 2026)

How close `align.py` puts written notes to where they're played. The scores were exported from the game (notes
rounded to sixteenths, no times), so for the three songs "right" means the beat the analyser heard there, which
is itself up to 20 ms late. The demo and the piano pieces are synthesized: their times are exact.

| Recording | Typical distance | Within 50 ms |
|---|---|---|
| Demo | 3 ms | 100% |
| Follow You | 7 ms | 100% |
| Clarity | 12 ms | 100% |
| Wake Me Up | 16 ms | 100% |
| Piano, steady | 6 ms | 100% |
| Piano, tempo drifting by a fifth either way, no drums | 8 ms | 98% |

The same scores were then spoiled. In another key, at half or twice the speed, with 64 beats repeated, and with
beats heard wrong, every song still comes out 97 to 100% within 50 ms. With a third of the notes gone and a fifth
wrong: 100, 100, 99 and 87% (Clarity). With 64 beats missing, what the score does have lands right, and
the gap is filled only where another part of it sounds the same. One part alone is usually enough (bass, guitar
or vocals: 89 to 100%), except where the notes exported were mostly wrong to begin with, and those are turned down.

**Telling a wrong file.** Match (0 to 1, at least 0.5 to be used): right scores 0.82 to 1.00, single parts 0.69 to
1.00, other songs' scores 0.00 to 0.24. Drums alone can't be told from another song's drums.

**Reading files other programs wrote.** 454 test files of the alphaTab project (MPL-2.0; used to check, not
included here): 235 Guitar Pro tabs of versions 3 to 8 and 219 MusicXML scores. All open, or say there are no
notes in them, which is true. Where the same tab is there in several versions, 68 of 82 pairs come out
identical and 3 differ only in how loud notes are. In 2, version 3 can't say something the others do (whether a
slide is picked again, tremolo picking), and 9 are different music under the same name. All 3,797
pitches that Guitar Pro 7 and 8 write beside their strings and frets agree. The bars of all 58 cases of
repeats, endings and jumps that alphaTab documents come in the right order. Of about 50,000 damaged copies, none
crashed the reader.

Not measured: lining up scores somebody else wrote with a recording of the same song. Those differ from the
recording in ways the ones above don't; the steps above are guesses at those.

### What the game hears while you play (December 2026)

Until now this had only been tried with synthesized strings, on which the game scored 96 to 100%. On real guitars it
was far worse, so most of the listening was made anew (`string_ear.gd`, `note_check.gd`). The recordings go through the
game's own code as if from a sound card, with a chart of exactly what was played: everything ought to count. Half of
them were used for learning and trying things; these are the other half, which nothing was tuned on:

| Played exactly right | Before | Now | Played a semitone off, now |
|---|---|---|---|
| Acoustic guitar solos (GuitarSet, 15): single notes | 78% | 98% | 10% |
| Acoustic guitar backing (GuitarSet, 15): chords | 62% | 89% | 5% |
| ...and the single notes between them | 40% | 70% | 7% |
| Electric guitar, a band's parts (Guitar-TECHS, 6, direct and from the amp): single notes | 33% | 89% | 5% |
| ...chords | 66% | 93% | 12% |
| Bass: the solos and electric parts at half speed, an octave lower | 49% | 76% | 4% |

Playing something else altogether, 6% of single notes and 14% of chords count by chance (3 and 6% before). Hits are
judged 5 to 20 ms early, which may be the collections' own timing (with synthesized strings it's under 1). There's no open collection of bass
guitar with its notes, hence the half speed.

**Singing:** of 20 recordings of people singing alone (vocadito) 94% of the notes count on Easy and 90% on Expert (92 and
83% before `voice_ear.gd`); three semitones off, 4 and 0%.

#### At home

Those recordings are cleaner than most homes. So the same half once more, as it would sound there: distorted, with mains
hum, through a cheap microphone, from a sound card that gives a twentieth of the level, and with a song coming out of
loudspeakers in the same room (three real songs without the part that's played, through a made-up room, 30 ms late). 15
seconds each of 16 to 21 recordings per row; before and now, with what counts a semitone off (for singing three) now:

| | Guitar solos | Guitar chords | Bass | Singing, Easy | Singing, Expert |
|---|---|---|---|---|---|
| A little distorted | 99 → 99% (8) | 93 → 94% (10) | 88 → 90% (5) | | |
| Very distorted | 100 → 100% (8) | 93 → 92% (13) | 90 → 91% (7) | | |
| Hum and hiss | 99 → 99% (6) | 92 → 91% (4) | 86 → 86% (2) | 92 → 93% (4) | 79 → 89% |
| Cheap microphone | 98 → 99% (11) | 90 → 91% (6) | 88 → 87% (9) | 90 → 94% (4) | 78 → 89% |
| Very quiet input | 44 → 98% (6) | 57 → 82% (4) | 40 → 85% (3) | 22 → 93% (4) | 17 → 88% |
| Loudspeakers, 12 dB quieter than the player | 98 → 99% (5) | 91 → 91% (9) | 88 → 86% (8) | 86 → 92% (3) | 72 → 85% |
| ...6 dB quieter | 97 → 98% (7) | 89 → 87% (11) | 85 → 85% (7) | 51 → 90% (3) | 37 → 83% |
| ...as loud as the player | 90 → 94% (5) | 81 → 83% (13) | 79 → 79% (7) | 13 → 83% (6) | 8 → 75% |

Distortion and hum turned out not to matter. Quiet inputs and loudspeakers did, above all for singers. The other way
round, the song's own guitarist or singer mustn't score for somebody who isn't playing. With nobody there, and the part at a quarter
of its loudness as the game has it, 46% of the guitar chords, 19% of the single notes and 15% of the bass notes used to count; now it's
13, 8 and 10%, about what something else altogether gets by chance. Of the sung notes 8% count (4% before).

It has a price where the player plays exactly what's on the recording, since then the two are hard to tell apart. With the
recordings' own guitarists, bassists and singers as the players and the loudspeakers 6 dB down, 92% of the chords count (98%
before), 79% of the single notes (79%), 59% of the bass notes (46%) and 88% of the sung ones on Easy (69%).

A low string used to sound like a new pluck at every swing (238 false attacks for 125 plucks of a clean synthesized bass, now 8).
In lines of such notes with known mistakes 7 of 303 wrong notes and 2 of 221 skipped ones counted, and now none does; with
a less regular tone, down to a low B, 10 of 297 and 4 of 244, now 7 and 2, for 10 fewer right ones of 3,299. On the
separated basses of two real songs 520 of 606 notes count as before, and a semitone off 57 of 584 (62 before).

The same note again used to be heard only when it had faded or came harder. Synthesized strings, with known mistakes put
in between:

| | Bass before | Bass now | Guitar before | Guitar now | Chords before | Chords now |
|---|---|---|---|---|---|---|
| 16th notes at 120 | 210 of 276 | 273 | 260 of 276 | 276 | 250 of 273 | 273 |
| ...with accents | 171 of 276 | 274 | 221 of 276 | 273 | 220 of 273 | 273 |
| 16th notes at 180 | 225 of 417 | 371 | 351 of 417 | 403 | 318 of 413 | 395 |

Wrong notes among them count about as often as before (over seven such patterns 30 of 152 on the bass, 28 before; 33 and 31
on the guitar; 39 of 155 chords, 37 before). Of the skipped ones no single note counts, and 10 of 109 chords (7 before). On the two real songs' basses 560 of 606 now count (520 before), and a semitone off 64 of 584 (57).

With a moment of sound missing four to eight times a second, as from a sound card that can't keep up, 12 of 143 skipped
notes count (24 before) and 14 of 157 wrong ones (16), and 1,970 of 2,004 right ones (1,952).

**The first seconds, and pitches that come back.** Beside loudspeakers the test play in which nobody sings still had 5 to 8
of 40 sung notes counted. Two or three came before the game knew the room, and the others where the song reached a note it
hadn't had for ten seconds, for which nothing was known any more. Judged again from what the microphone got in eight such
plays, 3 of 320 notes count (57 before). In four of the late singer's, whose voice comes back with the song's own, 116 of
136 notes count (118 before), and beside loudspeakers in time or with headphones all of them, as before.

The rooms are calculated, not recorded, and all of them are small. Nobody has tried it at home yet.

`scripts/measure_ears.py` does all this again (its loudspeakers play the demo song, or any other that's been analysed), and
learns the weights, given the same recordings.

### Parts played in (December 2026)

What `by_ear.gd` writes down when a part is played or sung into the chart editor, on the same recordings:

| Played or sung in | Right |
|---|---|
| Acoustic guitar solos: strokes found / the right note | 98% / 94% |
| Electric guitar: strokes found / the right note | 85% / 75% |
| Acoustic backing, as strums: strokes found / the root on the player's sheet | 86% / 77% |
| Singing: the note one person wrote down for it / the note another did | 70% / 75% |
| ...those two people with each other | 71% |

So singing is written down as well as people agree on it. Extra strokes (fingers on strings, notes the sheets leave out)
are about one in five on the acoustic. Whether a stroke is one string or a strum can't be told reliably on a real guitar,
where the others always sound along a little: the best way found was wrong for 24% of both. So the player says which.

With synthesized strings, varying in tone, loudness and picking, single notes and basses come out 99 to 100% right, and
through the chart editor with the song running 268 of 268. Drums and keys over MIDI: 261 of 261.

**Beside loudspeakers** the song is taken out of the recording first (`without_song.gd`). 15 seconds each of 21 recordings
from the unheard half, with three real songs playing as loud as the player; before and now:

| | Right before | Now | Without loudspeakers |
|---|---|---|---|
| Singing: the note one person wrote down | 6% | 72% | 72% |
| Acoustic guitar solos: strokes found / the right note / extra strokes | 83 / 72 / 32% | 96 / 94 / 9% | 98 / 95 / 16% |
| Bass | 16 / 40 / 40% | 66 / 80 / 12% | 67 / 78 / 23% |
| Electric guitar | 75 / 40 / 56% | 67 / 75 / 33% | 71 / 77 / 12% |
| Acoustic backing: strokes found / extra | 62 / 29% | 65 / 12% | 83 / 9% |

In rougher rooms, with a loudspeaker that distorts a little and two sound cards' clocks 50 ppm apart, it's 70% for singing
and 95 / 92 / 7% for solos. Takes to listen back to have 14 to 17 dB less of the song in them, 11 dB over the song at worst
where the two were as loud as each other.

**The delay** (`loopback.gd`) was found in all 105 recordings with loudspeakers, quieter than the player, as loud, or in
the rougher rooms, after two seconds typically and 4.6 at most. In the 21 without any it never claimed one. With the 40 solo
singers and eight of the songs above it was right in all 200 recordings, the song up to 20 dB quieter than the singer (after two
seconds typically, 10.8 at most), and claimed none in 80 without loudspeakers. A single tap on a quiet microphone could be
taken for them (2 of 40), and so could the first sound of a test play (about 1 in 20 of the rapped ones, whose voice then went
unheard for a while); since two separate comparisons have to show the delay, none was. The test-play
bot, as late as somebody who plays along with the loudspeakers, gets 91 to 98% of its notes with nothing
tuned; what's missing is from the first seconds, before the delay is known.

Not measured: real amplifiers with a lot of distortion, real bass guitars, and real rooms with loudspeakers in them. How the
cleaned recordings sound, nobody has judged yet.

### A guitar alone (December 2026)

All 360 GuitarSet recordings (`scripts/measure_chords.py`): 180 accompaniments, strummed or picked chords, and 180
solos, a single melody line. The truth is the chords the guitarists played, checked by hand. Players 00, 02 and 04 were
for trying things, 01, 03 and 05 only for the results. Major/minor chords right, % of the time:

| | Learn half | Test half |
|---|---|---|
| Accompaniments: the chord model (what imports use) | 90.7 | 81.9 |
| ...templates on the sound / on the transcribed notes / both | 76.4 / 83.1 / 83.3 | 72.2 / 82.2 / 81.7 |
| Solos (a melody line): the chord model | 12.8 | 1.5 |
| ...templates on the sound / on the notes / both | 16.7 / 18.1 / 18.4 | 20.0 / 20.3 / 23.8 |

By style, the model on accompaniments: singer-songwriter 95, rock 90, bossa nova 83, funk 70, jazz 70. Nearly all of
what it gets wrong is the root (8.5 % of the time; "no chord" 0.6 %, major for minor 1.5 %): jazz and funk voicings
that leave out the root or move quickly. 41 % of the wrong time is within 0.3 s of a change, but the model's changes
are 20 ms early at the median, so there's nothing to shift.

Beats and bar starts (Beat This!, F-measure): accompaniments 96.0 and 93.6 (jazz 91.0 and 86.1, the rest 92 or more);
solos 61.8 and 42.1. On a solo the beat came out at half speed in 33 of 180, but those tempos (56-100 BPM) overlap the
right ones (from 67), so no tempo rule separates them.

From a melody alone, neither the chords nor the bars can be told reliably. A guitar strumming alone is in good hands.

### Tried and not kept

* **The chord model, the sound and the notes weighed together** (a guitar alone, every weighting of the three with
  two kinds of smoothing, on the learn half): the model alone stayed best. On the test half the transcribed notes
  name major/minor as well as the model (82.2 against 81.9), but adding them to it didn't help on the learn half.
* **Moving the chord model's changes** 50-150 ms either way, or snapping them to beats from further away: within half a
  point either way.
* **Doubling a slow beat on a melody line** (below 80 BPM): would fix 17 of 33 half-speed solos and break 2 right ones
  there and 5 accompaniments, and real music has many slow songs. Not kept.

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

## Crashes and damaged files (December 2026)

| On purpose | Before | Now |
|---|---|---|
| The game killed at a random moment while saving a large chart, 300 times: the file was useless | 11 times | never |
| Something in a chart gone or of the wrong kind: script errors | 94 of 360 | none of 3,360 |
| The game started with damaged settings, scores, achievements or setlists: script errors | often | none of 250 |

75 healthy charts (imported songs, tabs, scores) come out of the mending with everything they had. Most errors at
the start came from another mistake: closing the game in its first seconds, while it was still looking for the analyser,
could end in one, or in a crash. That's mended too. Not tried: a real power cut (it can lose what the disk itself hasn't
written yet; the copy from before is there for that), and a disk that's really full (tests pretend).

## Many songs, long songs (December 2026)

`scripts/big_library.py` makes 600 songs and two long ones (10 and 20 minutes); `godot/tests/measure_speed.gd` times
the game with them. On a desktop PC:

| | Before | Now |
|---|---|---|
| The song list made the first time, or after an update that changes it | 8.0 s | 1.8 s |
| The game started, to its menu | 1.0 s | 0.3 s |
| Typing in the search | 40–72 ms a letter | 2–54 ms |
| Sorting the list | 58–116 ms | 42–70 ms |
| A change in the chart editor, in the 20-minute song | 100 ms | 57 ms |
| Saving the scores after a song, with years of play in them (14 MB) | about 1 s | under 0.1 s |

Choosing a song (15–19 ms), opening the 20-minute one (90–200 ms) and playing it (frames under 25 ms but for the first)
were fine already. With the 600 songs and the long one playing the game uses about 160 MB.
