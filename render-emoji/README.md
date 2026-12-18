Filename
===
render-emoji.swift

Author
===
Felix Wong

Description
===
Renders an emoji exactly as macOS draws it to a square PNG with a transparent background. Made for using real emoji as pixel-accurate references, e.g. to match colors, geometry or the font of a look-alike icon.

It draws through CoreText, so sequences that need text shaping come out as one glyph: keycaps (1️⃣), flags, ZWJ sequences and skin tones. Pillow can't do that without libraqm, and draws them as separate pieces or not at all.

macOS only: it uses AppKit and the system emoji font, so nothing needs installing.

Usage
===
`render-emoji.swift EMOJI OUT_PNG [--size N] [--margin N]`

EMOJI

* The emoji to draw, e.g. `1️⃣` or `ℹ️`. Quote it if your shell might split it.

OUT\_PNG

* Output path. Existing files are overwritten.

--size (default 160)

* Font size in points, which is 1 pixel per point. 160 is the largest bitmap size in Apple Color Emoji, so it gives Apple's own pixels without scaling.

--margin (default 0)

* Transparent margin around the drawn content, in pixels

Examples
===

* `render-emoji.swift ℹ️ info.png`: the information tile at 160x160
* `render-emoji.swift 7️⃣ seven.png`: a keycap digit, which needs shaping
* `for d in 0 1 2 3 4 5 6 7 8 9; do render-emoji.swift "${d}️⃣" "key_$d.png"; done`: all ten keycap digits
* `render-emoji.swift 🍌 banana.png --size 64 --margin 4`: a smaller emoji with some padding

Notes
===

* The canvas is cropped to what was actually drawn and centered on a square, so an emoji that fills its whole box (keycaps, ℹ️, 🔟) comes out exactly `--size` pixels wide, while others come out smaller.
* Sizes other than 160 are scaled by macOS from the nearest bitmap, so use 160 when exact pixels matter.
* Emoji glyphs belong to Apple; check the licence before publishing anything made from them.
