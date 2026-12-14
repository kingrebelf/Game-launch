#!/usr/bin/env python3
"""Draws the launcher's own generic art: the app icon (launcher/icon.png, launcher/icon.ico,
installer/icon.ico) and the installer's side and header pictures (installer/wizard.bmp,
installer/header.bmp). Needs Pillow. Run from the repository root: python tools/make_art.py"""
from PIL import Image, ImageDraw, ImageFilter, ImageFont

BG = (12, 13, 16)
PANEL = (21, 23, 28)
ACCENT = (79, 140, 255)
ACCENT2 = (57, 197, 187)
TEXT = (232, 234, 238)
DIM = (162, 168, 179)
FONT = "launcher/fonts/Oswald.ttf"


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def icon(size: int) -> Image.Image:
    s = size * 4  # draw big, then shrink for smooth edges
    im = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    # a diagonal accent gradient, masked to a rounded square
    grad = Image.new("RGBA", (s, s))
    gp = grad.load()
    for y in range(s):
        for x in range(s):
            gp[x, y] = lerp(ACCENT, ACCENT2, (x + y) / (2 * s)) + (255,)
    mask = Image.new("L", (s, s), 0)
    m = int(s * 0.04)
    ImageDraw.Draw(mask).rounded_rectangle((m, m, s - m, s - m), radius=int(s * 0.22), fill=255)
    im.paste(grad, (0, 0), mask)
    # an inner sheen
    sheen = Image.new("L", (s, s), 0)
    ImageDraw.Draw(sheen).ellipse((-s * 0.3, -s * 0.9, s * 1.3, s * 0.45), fill=46)
    sheen = Image.composite(sheen, Image.new("L", (s, s), 0), mask)
    im.paste((255, 255, 255, 255), (0, 0), sheen)
    # the play mark, with a soft shadow
    cx, cy, r = s * 0.53, s * 0.5, s * 0.27
    tri = [(cx - r * 0.75, cy - r), (cx - r * 0.75, cy + r), (cx + r, cy)]
    sh = Image.new("L", (s, s), 0)
    ImageDraw.Draw(sh).polygon([(x, y + s * 0.025) for x, y in tri], fill=110)
    sh = sh.filter(ImageFilter.GaussianBlur(s * 0.02))
    im.paste((8, 18, 40, 255), (0, 0), Image.composite(sh, Image.new("L", (s, s), 0), mask))
    ImageDraw.Draw(im).polygon(tri, fill=TEXT + (255,))
    return im.resize((size, size), Image.LANCZOS)


def vgrad(w, h, top, bottom):
    im = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(im)
    for y in range(h):
        d.line((0, y, w, y), fill=lerp(top, bottom, y / max(1, h - 1)))
    return im


def glow(im, box, colour, blur):
    layer = Image.new("RGBA", im.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).ellipse(box, fill=colour + (90,))
    layer = layer.filter(ImageFilter.GaussianBlur(blur))
    im.paste(layer, (0, 0), layer)


def centred(d, w, y, text, font, fill):
    tw = d.textlength(text, font=font)
    d.text(((w - tw) / 2, y), text, font=font, fill=fill)


def wizard():
    w, h = 164, 314
    im = vgrad(w, h, PANEL, BG).convert("RGBA")
    glow(im, (-20, 40, w + 20, 200), ACCENT, 30)
    ic = icon(84)
    im.paste(ic, ((w - 84) // 2, 70), ic)
    d = ImageDraw.Draw(im)
    centred(d, w, 178, "AUTBOT", ImageFont.truetype(FONT, 26), TEXT)
    centred(d, w, 210, "GAMES", ImageFont.truetype(FONT, 18), DIM)
    d.line((24, h - 40, w - 24, h - 40), fill=(58, 63, 74))
    centred(d, w, h - 32, "LAUNCHER", ImageFont.truetype(FONT, 12), DIM)
    return im.convert("RGB")


def header():
    w, h = 150, 57
    im = vgrad(w, h, PANEL, BG).convert("RGBA")
    ic = icon(40)
    im.paste(ic, (w - 48, 8), ic)
    d = ImageDraw.Draw(im)
    d.line((0, h - 2, w, h - 2), fill=ACCENT, width=2)
    return im.convert("RGB")


if __name__ == "__main__":
    big = icon(256)
    big.save("launcher/icon.png")
    sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    big.save("launcher/icon.ico", sizes=sizes)
    big.save("installer/icon.ico", sizes=sizes)
    wizard().save("installer/wizard.bmp")
    header().save("installer/header.bmp")
    print("art written")
