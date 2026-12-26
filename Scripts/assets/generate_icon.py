"""Draws the app icon from the same geometry as LogoMark in GameIcon.swift.

Needs Pillow. Usage: python generate_icon.py <output.png>
"""
import math
import sys

from PIL import Image, ImageDraw, ImageFilter

SIZE, SCALE = 1024, 4
OBSIDIAN, GUNMETAL, GRAPHITE = (9, 11, 14), (23, 27, 33), (39, 45, 52)
WHITE, AMBER = (242, 243, 245), (255, 181, 71)


def shapes(center, outer):
    inner, gap = outer * 0.74, outer * 0.10

    def point(i, r, shift):
        a = i * math.pi / 3 - math.pi / 2
        return center + math.cos(a) * r + shift, center + math.sin(a) * r

    halves = [[point(i, outer, s) for i in idx] + [point(i, inner, s) for i in reversed(idx)]
              for idx, s in (([0, 1, 2, 3], gap), ([3, 4, 5, 6], -gap))]
    half, w = outer * 0.52, outer * 0.13
    bar = [(center + half * 0.55 - w, center - half), (center + half * 0.55 + w, center - half),
           (center - half * 0.55 + w, center + half), (center - half * 0.55 - w, center + half)]
    return halves, bar


def main(path):
    n = SIZE * SCALE
    image = Image.new("RGB", (n, n), OBSIDIAN)
    draw = ImageDraw.Draw(image)
    for y in range(n):
        t = y / n
        draw.line([(0, y), (n, y)], fill=tuple(round(a + (b - a) * (1 - t)) for a, b in zip(OBSIDIAN, GUNMETAL)))
    for x in range(-n, n, 92 * SCALE):
        draw.line([(x, n), (x + n // 2, 0)], fill=GRAPHITE, width=2 * SCALE)

    halves, bar = shapes(n / 2, n * 0.335)
    glow = Image.new("L", (n, n), 0)
    ImageDraw.Draw(glow).polygon(bar, fill=150)
    glow = glow.resize((SIZE, SIZE)).filter(ImageFilter.GaussianBlur(46)).resize((n, n))
    image.paste(Image.new("RGB", (n, n), AMBER), (0, 0), glow)
    draw = ImageDraw.Draw(image)
    for polygon in halves:
        draw.polygon(polygon, fill=WHITE)
    draw.polygon(bar, fill=AMBER)
    image.resize((SIZE, SIZE), Image.LANCZOS).save(path, optimize=True)


if __name__ == "__main__":
    main(sys.argv[1])
