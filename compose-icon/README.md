Filename
===
compose-icon.swift

Author
===
Felix Wong

Description
===
Draws up to two overlays, each an emoji or a small image, over the bottom corners of a base image and centers everything on a square PNG with a transparent background. Made for app icons, e.g. a logo with a badge emoji in one corner and a smaller icon in the other.

macOS only: it uses AppKit and the system emoji font, so nothing needs installing.

Usage
===
`compose-icon.swift BASE_IMAGE OUT_PNG [--right OVERLAY] [--left OVERLAY] [--size N] [--shift N] [--inset N] [--left-nudge N] [--drop N] [--ring F] [--margin N]`

BASE\_IMAGE

* Any image macOS can open, including SVG. It's fitted into a 224px box.

OUT\_PNG

* Output path. Existing files are overwritten.

--right (default 🔐)

* The bottom-right overlay: an emoji, the path to an image file, or `none`

--left (default: no overlay)

* The bottom-left overlay: an emoji or the path to an image file. It mirrors the right overlay's position across the base's vertical midline.

--size (default 136)

* Emoji size in points, or an overlay image's side in pixels, for both overlays. Overlays grow or shrink around the center they have at 136.

--shift (default 32)

* How far right of the base's corner the right overlay sits, in pixels. The left overlay mirrors it.

--inset (default 0)

* Moves both overlays toward the middle, in pixels

--left-nudge (default 0)

* Moves only the left overlay toward the middle, in pixels, to balance a base that is not symmetric

--drop (default 0)

* Moves both overlays down, in pixels

--ring (default: no crop)

* Crops image overlays to a circle around their content, with a white ring this fraction of the circle's radius, e.g. `0.05`. Content is whatever differs from the image's top-left pixel, so it suits a dark circle on a plain square background.

--margin (default 8)

* Transparent margin around the drawn content, in pixels

Examples
===

* `compose-icon.swift logo.svg out.png`: 🔐 over the bottom-right corner
* `compose-icon.swift logo.png out.png --right badge.png`: an image instead of an emoji
* `compose-icon.swift logo.png out.png --left mark.png --size 102 --inset 12 --drop 20 --ring 0.05`: a circle-cropped image bottom-left and 🔐 bottom-right, both smaller, closer together and lower
* Add `--right none` to the last example to keep only the bottom-left overlay

Notes
===

* The canvas is cropped to what was actually drawn, so its size depends on the inputs.
* With `--right none`, the left overlay still mirrors where the default 🔐 would sit.
* Emoji glyphs and overlay images belong to their owners; check their licences before publishing an icon made with them.
