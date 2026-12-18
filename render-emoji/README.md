Filename
===
render-emoji.swift

Author
===
Felix Wong

Description
===
Renders an emoji exactly as macOS draws it to a square PNG with a transparent background, or draws look-alikes of Apple's blue keycap tiles (ℹ️ 1️⃣ 🔟) for any text, such as an A-Z set for Slack.

It draws real emoji through CoreText, so sequences that need text shaping come out as one glyph: keycaps (1️⃣), flags, ZWJ sequences and skin tones. Pillow can't do that without libraqm, and draws them as separate pieces or not at all.

The tiles use SF Pro and constants fitted to Apple's own bitmaps by `fit/fit.py` (see below), so a letter tile sits next to 1️⃣ as if it came from the same set.

macOS only: it uses AppKit, the system emoji font and SF Pro, so nothing needs installing.

Usage
===
`render-emoji.swift EMOJI OUT_PNG [--size N] [--margin N]`

`render-emoji.swift --tile TEXT OUT_PNG [--size N]`

`render-emoji.swift --tiles CHARS OUT_DIR [--size N] [--prefix P]`

EMOJI

* The emoji to draw, e.g. `1️⃣` or `ℹ️`. Quote it if your shell might split it.

OUT\_PNG

* Output path. Existing files are overwritten.

--tile TEXT

* Draw one tile with TEXT on it instead of an emoji, e.g. `A`, `?` or `10`. Short text works best: two characters fill the tile like 🔟 does.

--tiles CHARS

* Draw one tile per character of CHARS into OUT\_DIR, which is created if needed. Each file is named PREFIX plus the character, lowercased, e.g. `letter-a.png`; characters other than ASCII letters and digits use their hex code point, e.g. `letter-u003f.png` for `?`.

--size (default 160)

* Emoji mode: font size in points, which is 1 pixel per point. 160 is the largest bitmap size in Apple Color Emoji, so it gives Apple's own pixels without scaling.
* Tile modes: the tile's side in pixels. Tiles are drawn at 4x and scaled down, so any size is sharp.

--margin (default 0, emoji mode only)

* Transparent margin around the drawn content, in pixels

--prefix (default `letter-`, `--tiles` only)

* File name prefix for each tile

Examples
===

* `render-emoji.swift ℹ️ info.png`: the information tile at 160x160
* `render-emoji.swift 7️⃣ seven.png`: a keycap digit, which needs shaping
* `render-emoji.swift 🍌 banana.png --size 64 --margin 4`: a smaller emoji with some padding
* `render-emoji.swift --tiles ABCDEFGHIJKLMNOPQRSTUVWXYZ slack --size 128`: an A-Z set named `letter-a.png` to `letter-z.png`, ready to upload to Slack as `:letter-a:` to `:letter-z:`
* `render-emoji.swift --tile '?' question.png`: a single tile with a symbol

Refitting the tiles
===
`fit/fit.py` derives the tile constants in `render-emoji.swift`. Run it if a macOS update restyles the blue tiles. It renders the real ℹ️, 0️⃣-9️⃣ and 🔟 with this script, separates their shared background from the glyphs, then fits:

* a model of the tile (rounded square, gradient, rim shading and top gloss) to the background, and
* SF Pro's weight, cap height and baseline to the digits.

It prints the new Swift constants to paste over the old ones. It needs numpy, scipy and Pillow, declared inline (PEP 723), so [uv](https://docs.astral.sh/uv/) runs it with no venv to set up:

* `uv run fit/fit.py`: fit and print the constants (about a minute)
* `uv run fit/fit.py --fonts`: also rank other system fonts (Helvetica, SF Compact, ...) against the digits
* `uv run fit/fit.py --keep refs`: keep the reference renders in `refs/`

The tile model in `fit.py` mirrors `tileBackground()` in `render-emoji.swift`; change both together.

Notes
===

* In emoji mode the canvas is cropped to what was actually drawn and centered on a square, so an emoji that fills its whole box (keycaps, ℹ️, 🔟) comes out exactly `--size` pixels wide, while others come out smaller.
* Emoji sizes other than 160 are scaled by macOS from the nearest bitmap, so use 160 when exact pixels matter.
* Last fitted on macOS 27 against Apple Color Emoji: the tile background is within about 3.5/255 RMS of Apple's, and SF Pro at weight 684 overlaps the digit shapes best of the system fonts (0.89 against 0.73 for Helvetica Neue Bold in `fit.py --fonts`). A refit may land on slightly different numbers that look the same.
* Emoji glyphs belong to Apple, and the tiles imitate their style; check the licence before publishing anything made with either.
