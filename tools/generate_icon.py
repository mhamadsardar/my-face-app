#!/usr/bin/env python3
"""Generate the original MYFaces app icon.

Draws a simple watch (band, case, crown, glowing rings + hands) on a
violet-to-blue gradient, then writes every icon size the Flutter
template ships for iOS, Android and web. No Apple artwork is used.

Usage: python3 tools/generate_icon.py
Requires: Pillow (pip install Pillow)
"""

import math
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZE = 1024


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def draw_master():
    img = Image.new("RGB", (SIZE, SIZE))
    px = img.load()
    top = (58, 28, 140)      # deep violet
    bottom = (0, 110, 200)   # ocean blue
    for y in range(SIZE):
        for x in range(0, SIZE, 4):
            t = (x + y) / (2 * SIZE)
            color = lerp(top, bottom, t)
            for dx in range(4):
                if x + dx < SIZE:
                    px[x + dx, y] = color

    d = ImageDraw.Draw(img, "RGBA")
    cx = SIZE // 2

    # Band (top and bottom)
    band_w = 330
    for (y0, y1) in [(40, 300), (724, 984)]:
        d.rounded_rectangle(
            [cx - band_w // 2, y0, cx + band_w // 2, y1],
            radius=70,
            fill=(24, 18, 48, 255),
        )
    for i in range(3):  # band holes
        cy = 790 + i * 70
        d.ellipse([cx - 22, cy - 22, cx + 22, cy + 22], fill=(0, 0, 0, 160))

    # Case
    case = [cx - 300, 212, cx + 300, 812]
    d.rounded_rectangle(case, radius=170, fill=(18, 18, 24, 255),
                        outline=(210, 210, 220, 255), width=14)
    # Crown + side button
    d.rounded_rectangle([cx + 300, 350, cx + 345, 470], radius=18,
                        fill=(190, 190, 200, 255))
    d.rounded_rectangle([cx + 300, 530, cx + 332, 660], radius=14,
                        fill=(150, 150, 160, 255))

    # Face: glowing rings
    center = (cx, 512)
    rings = [((255, 45, 85), 235, 0.78), ((166, 255, 0), 180, 0.58),
             ((0, 229, 255), 125, 0.86)]
    for color, radius, fraction in rings:
        box = [center[0] - radius, center[1] - radius,
               center[0] + radius, center[1] + radius]
        d.arc(box, start=0, end=360, fill=color + (55,), width=34)
        d.arc(box, start=-90, end=-90 + 360 * fraction,
              fill=color + (255,), width=34)

    # Hands (10:09, the classic watch-ad time, drawn from scratch)
    def hand(angle_deg, length, width, color):
        a = math.radians(angle_deg - 90)
        d.line([center,
                (center[0] + math.cos(a) * length,
                 center[1] + math.sin(a) * length)],
               fill=color, width=width)

    hand(304.5, 130, 30, (255, 255, 255, 255))   # hour
    hand(54, 195, 22, (255, 255, 255, 255))      # minute
    hand(210, 215, 10, (255, 149, 0, 255))       # second
    d.ellipse([center[0] - 24, center[1] - 24,
               center[0] + 24, center[1] + 24], fill=(255, 149, 0, 255))
    d.ellipse([center[0] - 11, center[1] - 11,
               center[0] + 11, center[1] + 11], fill=(255, 255, 255, 255))

    # "MY" monogram badge (MYFaces branding)
    d.rounded_rectangle([56, 56, 252, 176], radius=36,
                        fill=(255, 255, 255, 235))
    try:
        font = ImageFont.truetype(
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 92)
    except OSError:
        font = ImageFont.load_default()
    d.text((154, 116), "MY", font=font, anchor="mm", fill=(58, 28, 140, 255))
    return img


def write_resized(master, rel_path):
    path = os.path.join(ROOT, rel_path)
    if not os.path.exists(path):
        print("skip (missing):", rel_path)
        return
    with Image.open(path) as existing:
        size = existing.size
    master.resize(size, Image.LANCZOS).save(path)
    print("wrote", rel_path, size)


def main():
    master = draw_master()
    master.save(os.path.join(ROOT, "tools", "app_icon_1024.png"))

    ios_dir = "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    for name in sorted(os.listdir(os.path.join(ROOT, ios_dir))):
        if name.endswith(".png"):
            write_resized(master, os.path.join(ios_dir, name))

    for density in ["mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"]:
        write_resized(
            master,
            f"android/app/src/main/res/mipmap-{density}/ic_launcher.png",
        )

    for name in ["Icon-192.png", "Icon-512.png",
                 "Icon-maskable-192.png", "Icon-maskable-512.png"]:
        write_resized(master, os.path.join("web/icons", name))
    write_resized(master, "web/favicon.png")


if __name__ == "__main__":
    main()
