# Riffline in other languages

The game is written in English and can be shown in any language there's a file for, under
Settings > Language. Spanish, French, German, Brazilian Portuguese, Russian and Japanese are there as **first
drafts**: they were written by a machine (Claude) and nobody who speaks the languages has gone through them yet.
French uses "tu", German "du", Portuguese "você", Russian "ты" and Japanese です/ます, as games usually do. Japanese
keeps PERFECT, GREAT, GOOD and MISS, and EASY to EXPERT, in Latin letters like other rhythm games there.

## Improving or adding a language

Each language is one file, `godot/i18n/<code>.po`, in the format that translation programs such as
[Poedit](https://poedit.net) open. To start one:

```bash
python scripts/translations.py new fr       # makes godot/i18n/fr.po, ready to fill in
python scripts/translations.py check        # finds anything that would break
```

You don't need to build anything to try it: put the file in the `i18n` folder of the game's own folder
(`%APPDATA%\Riffline\i18n` on Windows; make the folder if it isn't there) and choose it in Settings.
That copy is used instead of the one that came with the game.

What to know:
* `%s`, `%d`, `%+d` are filled in by the game, in that order, so a translation must have the same ones in
  the same order. `%%` is a per cent sign.
* Keep the spaces at the beginning and end of a text.
* Notes (C, F#), chords (Em) and tunings (Drop D) stay as they are. So do song titles and lyrics.
* A text without a translation shows in English, so a file can be used before it's finished.
* Buttons are short. Where a row gets tight the words shrink, then end in "…". The chart editor's step buttons
  in particular have room for about six letters on a phone: "|◀ mes." rather than "|◀ mesure".
* A name inside a sentence ("About ten minutes on guitar") is written small, except in languages that write
  nouns with a capital (`CAPITAL_NOUNS` in `godot/scripts/words.gd`).
* Some texts are only heard, never seen: what a screen reader says for a chart or a button that shows a sign
  ("Play or pause"). Keep them plain.
* When somebody who speaks the language has gone through the whole file, take the `X-Status: draft` line
  out of its header. Until then the game offers the language but never chooses it by itself.

## Writing texts in the code

* In a function: `tr("Play again")`. In a static function: `Words.t("Play again")`.
* With something filled in: `tr("Added to %s") % name`, never `tr("Added to ") + name`.
* One or many: `tr_n("%d song", "%d songs", n) % n`.
* Texts in a constant table stay in English there and go through `tr(...)` where they're shown. List the
  table in `TABLES` in `scripts/translations.py`.
* What players or songs bring along (titles, names, lyrics) isn't translated. Godot's own automatic
  translating is off for that reason: a song called "Drums" keeps its name.
* Afterwards: `python scripts/translations.py update`. A test fails until it's been done.

**The tryout.** `check_layout.gd -- --language=xx` opens every screen in a made-up language, English with
accents and a third longer. A word without accents wasn't made translatable; a button that no longer fits
wouldn't fit in German. `scripts/check_all.py` runs it at every screen size, and every real language too.

Barlow, the game's typeface, has the letters of the languages written in the Latin alphabet. Menus in other
alphabets (Russian, Japanese, Greek, Korean, Chinese, Arabic, Hebrew, Hindi, Thai) use the Noto Sans fonts that come
with the game. To see every screen in a language, also one that's still a draft, as pictures:

```bash
godot --path godot -- --screenshots=FOLDER --view=1126x520 --in-language=ja
```
