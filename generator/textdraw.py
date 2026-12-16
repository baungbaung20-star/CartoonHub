"""Draw the main text (Burmese / English) on a generated image.

Needs Pillow built with raqm (pip wheels have it; Burmese shaping depends on it) and a Burmese font
(Noto Sans Myanmar - apt package fonts-noto-core). If something is missing we warn and return the
image unchanged, so a content run never fails because of text.
"""
import os
import re
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont, features

_HERE = os.path.dirname(os.path.abspath(__file__))
# repo ထဲ generator/fonts/ ကို Pyidaungsu (ဒါမှမဟုတ် တခြား Myanmar Unicode) .ttf ထည့်ထားရင် အဲဒါကို ဦးစားပေးသုံးမယ်
BURMESE_CANDIDATES = [
    os.path.join(_HERE, "fonts", "Pyidaungsu-Bold.ttf"),
    os.path.join(_HERE, "fonts", "Pyidaungsu-2.5.3_Bold.ttf"),
    os.path.join(_HERE, "fonts", "Pyidaungsu-Regular.ttf"),
    os.path.join(_HERE, "fonts", "Pyidaungsu-2.5.3_Regular.ttf"),
    os.path.join(_HERE, "fonts", "Pyidaungsu.ttf"),
    "/usr/share/fonts/truetype/noto/NotoSansMyanmar-Bold.ttf",
    "/usr/share/fonts/truetype/noto/NotoSansMyanmar-Regular.ttf",
    "/usr/share/fonts/opentype/noto/NotoSansMyanmar-Bold.ttf",
    "/usr/share/fonts/truetype/noto/NotoSerifMyanmar-Bold.ttf",
    "/usr/share/fonts/truetype/padauk/Padauk-Bold.ttf",
]
LATIN_CANDIDATES = [
    "/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
]
SIZE_FACTOR = {"small": 0.8, "auto": 1.0, "medium": 1.0, "large": 1.25}

_MY = re.compile(r"[က-႟ꩠ-ꩿꧠ-꧿]")
# break before a consonant unless it is a final consonant (followed by asat/virama) or stacked (after virama)
_SYL = re.compile(r"(?<!္)(?=[က-အဥ-ဧဩဪဿ၎ၐ-ၕ](?![်္]))")


def _find(cands, fc_query, must_contain=None):
    env = os.environ.get("CH_FONT_" + fc_query.split(":")[0].replace(" ", "_").upper())
    if env and os.path.exists(env):
        return env
    for p in cands:
        if os.path.exists(p):
            return p
    try:
        out = subprocess.run(["fc-match", "-f", "%{family}|%{file}", fc_query], capture_output=True, text=True, timeout=10).stdout
        fam, _, f = out.partition("|")
        # fc-match always returns *something*; for Burmese only accept a real Myanmar font
        if f and os.path.exists(f) and (not must_contain or any(k in fam.lower() for k in must_contain)):
            return f
    except Exception:  # noqa: BLE001
        pass
    return None


def _has_my(s):
    return bool(_MY.search(s))


class _Fonts:
    def __init__(self):
        self.my_path = _find(BURMESE_CANDIDATES, "Noto Sans Myanmar:bold", must_contain=("myanmar", "padauk", "pyidaungsu"))
        self.lat_path = _find(LATIN_CANDIDATES, "Noto Sans:bold")
        self._cache = {}

    def get(self, burmese, size):
        path = self.my_path if burmese else (self.lat_path or self.my_path)
        key = (path, size)
        if key not in self._cache:
            engine = ImageFont.Layout.RAQM if features.check("raqm") else ImageFont.Layout.BASIC
            self._cache[key] = ImageFont.truetype(path, size, layout_engine=engine)
        return self._cache[key]


def _runs(text):
    """Split into (is_burmese, chunk) runs; spaces/punctuation stay with the surrounding run."""
    runs = []
    for ch in text:
        b = bool(_MY.match(ch))
        if ch == " " and runs:
            b = runs[-1][0]          # space stays with the previous run
        elif ch in ".,!?-:;'\"()/&+%":
            b = False                # Latin punctuation: Noto Sans Myanmar has no glyph for these (shows a box)
        if runs and runs[-1][0] == b:
            runs[-1][1] += ch
        else:
            runs.append([b, ch])
    return runs


def _width(draw, fonts, text, size):
    return sum(draw.textlength(chunk, font=fonts.get(b, size)) for b, chunk in _runs(text))


def _wrap(draw, fonts, text, size, max_w):
    lines = []
    for para in text.split("\n"):
        words = para.split(" ")
        cur = ""
        for w in words:
            cand = (cur + " " + w).strip() if cur else w
            if _width(draw, fonts, cand, size) <= max_w:
                cur = cand
                continue
            if cur:
                lines.append(cur)
                cur = ""
            if _width(draw, fonts, w, size) <= max_w:
                cur = w
                continue
            # one long word (Burmese has few spaces): break at syllable boundaries
            parts = [p for p in _SYL.split(w) if p] if _has_my(w) else list(w)
            piece = ""
            for p in parts:
                if piece and _width(draw, fonts, piece + p, size) > max_w:
                    lines.append(piece)
                    piece = p
                else:
                    piece += p
            cur = piece
        if cur:
            lines.append(cur)
    return lines


def _draw_line(draw, fonts, xy_center, line, size, fill, stroke):
    total = _width(draw, fonts, line, size)
    x = xy_center[0] - total / 2
    y = xy_center[1]
    for b, chunk in _runs(line):
        f = fonts.get(b, size)
        draw.text((x, y), chunk, font=f, fill=fill, stroke_width=stroke, stroke_fill=(0, 0, 0, 255))
        x += draw.textlength(chunk, font=f)


def draw_main_text(img, text, size="auto", pos="bottom", sub=None):
    """Return an RGB image with `text` (and optional smaller `sub` line) drawn on a translucent band."""
    text = (text or "").strip()
    if not text:
        return img
    fonts = _Fonts()
    if _has_my(text) and not fonts.my_path:
        print("[warn] no Burmese font found - text not drawn (apt install fonts-noto-core)", file=sys.stderr)
        return img
    if sub and _has_my(sub) and not fonts.my_path:
        print("[warn] no Burmese font - skipping the Burmese sub line", file=sys.stderr)
        sub = None
    if not (fonts.lat_path or fonts.my_path):
        print("[warn] no font found - text not drawn", file=sys.stderr)
        return img
    need_my = _has_my(text) or bool(sub and _has_my(sub))
    if need_my and not features.check("raqm"):
        print("[warn] Pillow has no raqm - Burmese shaping may look wrong", file=sys.stderr)

    img = img.convert("RGBA")
    W, H = img.size
    over = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(over)

    margin = int(W * 0.06)
    max_w = W - 2 * margin
    max_h = int(H * (0.34 if sub else 0.30))
    factor = SIZE_FACTOR.get(size, 1.0)
    fsize = int(W * 0.085 * factor)
    min_size = int(W * 0.035)

    # shrink until it fits the band (auto-fit); manual size only changes the starting point
    while True:
        lines = _wrap(d, fonts, text, fsize, max_w)
        line_h = int(fsize * 1.55)
        sub_size = max(int(fsize * 0.62), min_size)
        sub_lines = _wrap(d, fonts, sub, sub_size, max_w) if sub else []
        sub_h = int(sub_size * 1.5) * len(sub_lines)
        block_h = line_h * len(lines) + sub_h
        if block_h <= max_h or fsize <= min_size:
            break
        fsize -= 2

    pad = int(W * 0.03)
    band_h = block_h + 2 * pad
    if pos == "top":
        top = margin // 2
    elif pos == "center":
        top = (H - band_h) // 2
    else:
        top = H - band_h - margin // 2
    d.rounded_rectangle((margin // 2, top, W - margin // 2, top + band_h), radius=int(W * 0.04), fill=(0, 0, 0, 150))

    y = top + pad
    stroke = max(2, fsize // 16)
    for ln in lines:
        _draw_line(d, fonts, (W / 2, y), ln, fsize, (255, 255, 255, 255), stroke)
        y += line_h
    for ln in sub_lines:
        _draw_line(d, fonts, (W / 2, y), ln, sub_size, (255, 224, 130, 255), max(1, sub_size // 18))
        y += int(sub_size * 1.5)
    return Image.alpha_composite(img, over).convert("RGB")


def draw_file(path, text, size="auto", pos="bottom", sub=None):
    im = Image.open(path).convert("RGB")
    out = draw_main_text(im, text, size=size, pos=pos, sub=sub)
    out.save(path, quality=90)
