"""Draws MacroVault's icon: a vault door with a glowing macro slash.

A dark rounded tile with a thin blue rim (the blue of MacroVault's chat
prefix), a steel vault door with bolts around its rim, and a glowing "/" in
the middle. Drawn at 1024px and scaled down for clean edges.

Writes:
  Media/MacroVaultIcon.tga   64x64, addon list and window title
  art/MacroVaultIcon-400.png 400x400, for CurseForge

Usage (from the addon folder): python -I art/make_icon.py
"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

S = 1024
BLUE = (24, 168, 255)
RADIUS = 176  # tile corner


def rounded_mask(size, inset, radius):
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((inset, inset, size - 1 - inset, size - 1 - inset), radius, fill=255)
    return mask


def vertical_gradient(size, top, bottom):
    grad = Image.new("RGBA", (size, size))
    draw = ImageDraw.Draw(grad)
    for y in range(size):
        t = y / (size - 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,)
        draw.line((0, y, size, y), fill=c)
    return grad


def circle(draw, cx, cy, r, **kw):
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), **kw)


def build(rim):
    """rim: width of the blue rim at 1024px. The in-game icon is drawn as small
    as 16px, where the CurseForge rim would vanish, so it gets a wider one."""
    tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # Rim, then the dark body inside it.
    rim_fill = Image.new("RGBA", (S, S), (30, 110, 165, 255))
    tile.paste(rim_fill, (0, 0), rounded_mask(S, 0, RADIUS))
    body = vertical_gradient(S, (24, 32, 44), (10, 14, 22))
    tile.paste(body, (0, 0), rounded_mask(S, rim, RADIUS - rim))

    cx = cy = S // 2
    door = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(door)

    # Door: outer steel ring, darker face, inner ring.
    circle(d, cx, cy, 380, fill=(120, 132, 148, 255))
    circle(d, cx, cy, 352, fill=(70, 80, 94, 255))
    circle(d, cx, cy, 300, fill=(36, 44, 56, 255))
    circle(d, cx, cy, 286, outline=(92, 104, 120, 255), width=10)

    # Bolts around the rim.
    for i in range(12):
        a = math.tau * i / 12
        bx, by = cx + math.cos(a) * 326, cy + math.sin(a) * 326
        circle(d, bx, by, 15, fill=(150, 162, 178, 255))
        circle(d, bx - 4, by - 4, 6, fill=(200, 210, 222, 255))

    # Shading: lighter top-left, darker bottom-right.
    shade = Image.new("L", (S, S), 0)
    ImageDraw.Draw(shade).ellipse((cx - 380, cy - 380, cx + 380, cy + 380), fill=255)
    light = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    lmask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(lmask).ellipse((cx - 520, cy - 560, cx + 200, cy + 160), fill=40)
    lmask = ImageChops.multiply(lmask.filter(ImageFilter.GaussianBlur(60)), shade)
    light.putalpha(lmask)
    door = Image.alpha_composite(door, light)
    tile = Image.alpha_composite(tile, door)

    # The slash: a slanted bar, glowing.
    slash = Image.new("L", (S, S), 0)
    half_w, half_h, lean = 46, 210, 92
    ImageDraw.Draw(slash).polygon([
        (cx + lean - half_w, cy - half_h),
        (cx + lean + half_w, cy - half_h),
        (cx - lean + half_w, cy + half_h),
        (cx - lean - half_w, cy + half_h),
    ], fill=255)
    glow = Image.new("RGBA", (S, S), BLUE + (0,))
    glow.putalpha(slash.filter(ImageFilter.GaussianBlur(36)).point(lambda v: int(v * 0.95)))
    tile = Image.alpha_composite(tile, glow)

    fill = vertical_gradient(S, (150, 220, 255), (40, 150, 245))
    fill.putalpha(slash)
    tile = Image.alpha_composite(tile, fill)

    # Keep the tile's own outline.
    tile.putalpha(ImageChops.multiply(tile.getchannel("A"), rounded_mask(S, 0, RADIUS)))
    return tile


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(sys.argv[0])))
    build(64).resize((64, 64), Image.LANCZOS).save(
        os.path.join(root, "Media", "MacroVaultIcon.tga"), compression=None)
    build(28).resize((400, 400), Image.LANCZOS).save(os.path.join(root, "art", "MacroVaultIcon-400.png"))


if __name__ == "__main__":
    main()
