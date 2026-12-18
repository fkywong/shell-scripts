# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "pillow"]
# ///
"""Refit render-emoji's --tile constants against Apple Color Emoji.

Renders the real ℹ️, 0️⃣-9️⃣ and 🔟 with render-emoji.swift, separates their shared
background from the glyphs, fits a parametric tile model to the background and SF Pro's
size and placement to the digits, then prints the Swift constants to paste into
render-emoji.swift. The model here must stay in sync with tileBackground() there.

  uv run fit/fit.py [--fonts] [--keep DIR]
"""
import argparse
import os
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import binary_dilation
from scipy.optimize import minimize

HERE = os.path.dirname(os.path.abspath(__file__))
RENDER = os.path.join(HERE, "..", "render-emoji.swift")
REFS = {**{d: f"{d}️⃣" for d in "0123456789"}, "info": "ℹ️", "ten": "\U0001F51F"}
N = 160
SFNS = "/System/Library/Fonts/SFNS.ttf"


# --- References ----------------------------------------------------------------------------

def render_refs(out_dir):
  for name, emoji in REFS.items():
    subprocess.run([RENDER, emoji, os.path.join(out_dir, f"{name}.png")], check=True, stdout=subprocess.DEVNULL)
  return {n: np.array(Image.open(os.path.join(out_dir, f"{n}.png")).convert("RGBA")).astype(float) for n in REFS}


def clean_background(refs):
  """Average each pixel over the references whose glyph doesn't cover it."""
  A = np.stack(list(refs.values()))
  # First pass: glyphs are white. The top gloss is nearly as bright, so be stricter there.
  def white(a):
    m = a[..., :3].min(-1)
    w = m > 200
    w[:50] = m[:50] > 235
    return binary_dilation(w, iterations=3)
  G = np.stack([white(a) for a in A])
  W = (~G).astype(float)
  cnt = W.sum(0)
  bg = (A * W[..., None]).sum(0) / np.maximum(cnt, 1)[..., None]
  # Refine: anything that differs from the current estimate is glyph.
  for _ in range(2):
    G = np.stack([binary_dilation(np.abs(a[..., :3] - bg[..., :3]).max(-1) > 6, iterations=2) for a in A])
    W = (~G).astype(float)
    cnt = W.sum(0)
    bg = (A * W[..., None]).sum(0) / np.maximum(cnt, 1)[..., None]
  return bg, cnt > 0


# --- Tile model (mirror of tileBackground() in render-emoji.swift) --------------------------

NAMES = ["radius", "faceTop.r", "faceTop.g", "faceTop.b", "faceBot.r", "faceBot.g", "faceBot.b", "faceGamma",
         "edgeTop.r", "edgeTop.g", "edgeTop.b", "edgeBot.r", "edgeBot.g", "edgeBot.b", "rimWidth", "rimPower",
         "glossInset", "glossColor.r", "glossColor.g", "glossColor.b", "glossAlpha", "glossLength", "glossPower",
         "glossSoft"]
# Start from the constants render-emoji.swift ships with (fitted on macOS 27), so a refit only
# has to follow Apple's changes and doesn't wander into a different local minimum.
P0 = [34.2, 133.8, 172.4, 207.2, 92.1, 118.4, 142.9, 1.21, 72.1, 92.7, 112.3, 78.0, 101.2, 121.1, 11.0, 0.587,
      8.1, 255.0, 253.6, 248.4, 0.652, 36.4, 1.142, 1.26]
BOUNDS = ([(28, 40)] + [(60, 255)] * 6 + [(0.4, 2.5)] + [(0, 160)] * 6 + [(3, 25), (0.3, 3), (5, 11)]
          + [(150, 255)] * 3 + [(0, 1), (10, 80), (0.3, 3), (0.3, 3)])


def sdf_rrect(px, py, x0, y0, x1, y1, r):
  qx = np.abs(px - (x0 + x1) / 2) - ((x1 - x0) / 2 - r)
  qy = np.abs(py - (y0 + y1) / 2) - ((y1 - y0) / 2 - r)
  return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r


def render_tile(p, ss=2):
  (R, tr, tg, tb, br, bg_, bb, gam, er, eg, eb, ebr, ebg, ebb, rimw, rimp, hin, hr, hg, hb, ha, hlen, hp, hsoft) = p
  c = (np.arange(N * ss) + 0.5) / ss
  PX, PY = np.meshgrid(c, c)
  y = PY / N
  t = y ** gam
  face = np.stack([tr + (br - tr) * t, tg + (bg_ - tg) * t, tb + (bb - tb) * t], -1)
  d = -sdf_rrect(PX, PY, 0, 0, N, N, R)
  w = np.clip(d / rimw, 0, 1) ** rimp
  edge = np.stack([er + (ebr - er) * y, eg + (ebg - eg) * y, eb + (ebb - eb) * y], -1)
  col = edge + (face - edge) * w[..., None]
  dh = -sdf_rrect(PX, PY, hin, hin, N - hin, N + 50, max(R - hin, 1))
  fade = np.clip(1 - (PY - hin) / hlen, 0, 1) ** hp
  a = (ha * np.clip(dh / hsoft + 0.5, 0, 1) * fade)[..., None]
  col = col + (np.array([hr, hg, hb]) - col) * a
  alpha = np.clip(d * ss + 0.5, 0, 1)
  out = np.concatenate([col * alpha[..., None], alpha[..., None] * 255], -1)   # premultiplied
  return out.reshape(N, ss, N, ss, 4).mean((1, 3))


def fit_tile(bg, valid):
  target = bg[..., :3] * bg[..., 3:] / 255

  def loss(p):
    v = float(np.mean((render_tile(p)[..., :3] - target)[valid] ** 2))
    return v if np.isfinite(v) else 1e9

  p = np.clip(P0, [b[0] for b in BOUNDS], [b[1] for b in BOUNDS])
  print(f"tile: start RMSE {loss(p) ** .5:.2f}", file=sys.stderr)
  r = minimize(loss, p, method="Powell", bounds=BOUNDS, options={"maxiter": 6000, "xtol": 1e-2, "ftol": 1e-6})
  r = minimize(loss, r.x, method="Powell", bounds=BOUNDS, options={"maxiter": 6000, "xtol": 1e-3, "ftol": 1e-8})
  print(f"tile: fitted RMSE {r.fun ** .5:.2f}", file=sys.stderr)
  return dict(zip(NAMES, r.x))


# --- Glyph ---------------------------------------------------------------------------------

def coverage(a, bg):
  return np.clip((a[..., :3].mean(-1) - bg[..., :3].mean(-1)) / (255 - bg[..., :3].mean(-1) + 1e-6), 0, 1)


def load_font(path, px, axes=None, index=0):
  f = ImageFont.truetype(path, px, index=index)
  if axes:
    vals = []
    for ax in f.get_variation_axes():
      name = ax["name"].decode() if isinstance(ax["name"], bytes) else ax["name"]
      vals.append(axes.get(name, ax["default"]))
    f.set_variation_by_axes(vals)
  return f


def draw_glyph(make_font, ch, cap, base, ss=4):
  """Sized so 'H' is `cap` units tall, baseline at `base`, centred on the advance width."""
  probe = make_font(1000)
  cap_ratio = -probe.getbbox("H", anchor="ls")[1] / 1000
  f = make_font(round(cap / cap_ratio * ss))
  im = Image.new("L", (N * ss, N * ss), 0)
  ImageDraw.Draw(im).text((N * ss / 2 - f.getlength(ch) / 2, base * ss), ch, font=f, fill=255, anchor="ls")
  return np.array(im.resize((N, N), Image.BOX)) / 255.0


def iou(make_font, digits, cap, base):
  s = [np.minimum(r, m).sum() / np.maximum(r, m).sum()
       for d, m in digits.items() for r in [draw_glyph(make_font, d, cap, base)]]
  return float(np.mean(s))


def sfns(weight, width=100):
  return lambda px: load_font(SFNS, px, {"Weight": weight, "Width": width, "Optical Size": 96})


def rank_fonts(digits, glyph):
  """Score other fonts at the fitted cap height and baseline, each at its best listed weight."""
  cap, base = glyph["capHeight"], glyph["baseline"]
  F, S = "/System/Library/Fonts/", "/System/Library/Fonts/Supplemental/"
  cands = [(f"SF Pro wght {w:.0f} (fitted)", sfns(glyph["wght"])) for w in [glyph["wght"]]]
  cands += [(f"SF Pro wght {w}", sfns(w)) for w in (600, 750)]
  cands += [(f"SF Pro Rounded wght {w}", (lambda w: lambda px: load_font(F + "SFNSRounded.ttf", px, {"Weight": w}))(w))
            for w in (600, 650, 700, 750)]
  cands += [(f"SF Compact wght {w}", (lambda w: lambda px: load_font(F + "SFCompact.ttf", px, {"Weight": w}))(w))
            for w in (600, 650, 700, 750)]
  cands += [("Helvetica Neue Bold", lambda px: load_font(F + "HelveticaNeue.ttc", px, index=1)),
            ("Helvetica Bold", lambda px: load_font(F + "Helvetica.ttc", px, index=1)),
            ("Arial Bold", lambda px: load_font(S + "Arial Bold.ttf", px)),
            ("Arial Rounded Bold", lambda px: load_font(S + "Arial Rounded Bold.ttf", px))]
  scores = sorted(((iou(mk, digits, cap, base), name) for name, mk in cands), reverse=True)
  for s, name in scores:
    print(f"fonts: {s:.4f}  {name}", file=sys.stderr)


def fit_glyph(refs, bg):
  digits = {d: coverage(refs[d], bg) for d in "0123456789"}
  ys = np.where(np.stack(list(digits.values())).max(0) > 0.5)[0]
  cap0, base0 = float(ys.max() + 1 - ys.min()), float(ys.max() + 1)   # rough start from the ink
  return digits, cap0, base0


def optimise_glyph(digits, cap0, base0):
  def neg(p):
    return -iou(sfns(p[0]), digits, p[1], p[2])
  x0 = [684, cap0 - 2, base0]
  simplex = [x0, [x0[0] + 40, x0[1], x0[2]], [x0[0], x0[1] + 2, x0[2]], [x0[0], x0[1], x0[2] + 1]]
  r = minimize(neg, x0, method="Nelder-Mead",
               options={"xatol": 0.2, "fatol": 1e-4, "maxfev": 120, "initial_simplex": simplex})
  print(f"glyph: SF Pro mean IoU {-r.fun:.4f}", file=sys.stderr)
  return {"wght": r.x[0], "capHeight": r.x[1], "baseline": r.x[2]}


# --- Output --------------------------------------------------------------------------------

def swift_constants(t, g):
  rgb = lambda k: f"[{t[k + '.r']:.1f}, {t[k + '.g']:.1f}, {t[k + '.b']:.1f}]"
  return "\n".join([
      f"let radius = {t['radius']:.1f}",
      f"let faceTop = {rgb('faceTop')}, faceBot = {rgb('faceBot')}",
      f"let faceGamma = {t['faceGamma']:.2f}",
      f"let edgeTop = {rgb('edgeTop')}, edgeBot = {rgb('edgeBot')}",
      f"let rimWidth = {t['rimWidth']:.1f}, rimPower = {t['rimPower']:.3f}",
      f"let glossInset = {t['glossInset']:.1f}",
      f"let glossColor = {rgb('glossColor')}",
      f"let glossAlpha = {t['glossAlpha']:.3f}, glossLength = {t['glossLength']:.1f}, "
      f"glossPower = {t['glossPower']:.3f}, glossSoft = {t['glossSoft']:.2f}",
      f'let fontAxes: [String: Double] = ["wght": {g["wght"]:.0f}, "wdth": 100, "opsz": 96]',
      f"let capHeight = {g['capHeight']:.1f}, baseline = {g['baseline']:.1f}",
  ])


def main():
  ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
  ap.add_argument("--fonts", action="store_true", help="also rank other system fonts against the digits")
  ap.add_argument("--keep", metavar="DIR", help="keep the reference renders in DIR")
  args = ap.parse_args()

  with tempfile.TemporaryDirectory() as tmp:
    out = args.keep or tmp
    os.makedirs(out, exist_ok=True)
    refs = render_refs(out)
  bg, valid = clean_background(refs)
  tile = fit_tile(bg, valid)
  digits, cap0, base0 = fit_glyph(refs, bg)
  glyph = optimise_glyph(digits, cap0, base0)
  if args.fonts:
    rank_fonts(digits, glyph)
  print(swift_constants(tile, glyph))


if __name__ == "__main__":
  main()
