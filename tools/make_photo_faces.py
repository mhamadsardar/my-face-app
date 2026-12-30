#!/usr/bin/env python3
"""Build Apple Watch "Photos" .watchface files from this app's own artwork.

Format reference: github.com/banjun/WatchFaceDumper (MIT license) — the
Watchface library's Face/Metadata/Resources models. This format is
undocumented by Apple; a generated file is NOT proven to install until it
has been tested on a real iPhone + Apple Watch. The user must still
confirm in the Watch app ("Add to My Faces").

A .watchface file is a ZIP with, at its root:
  face.json                 version 4, "face type": "photos",
                            "resource directory": true, customization
                            {color "none", content "custom", position "top"},
                            complications {}
  metadata.json             version 2, device_size copied from
                            ios/WatchFaces/solar.watchface,
                            complications_names top/bottom "Off", empty
                            complication_sample_templates / complications_item_ids
  snapshot.png              same pixel size as in the solar file
  no_borders_snapshot.png   same pixel size as in the solar file
  Resources/Images.plist    imageList, version 1
  Resources/<face-id>.jpg   384x480 artwork
  Resources/<face-id>.mov   matching 1-second video (ffmpeg)

Usage (from project root):
  python3 tools/make_photo_faces.py              # erbil-city only (test first)
  python3 tools/make_photo_faces.py erbil-city   # explicit face id(s)

Output: ios/WatchFaces/<face-id>.watchface plus a base64 copy at
binary-assets/ios/WatchFaces/<face-id>.watchface.b64 (the GitHub push is
text-only; Codemagic restores binary assets before building, and
tools/add_watchfaces_to_xcode.py bundles every ios/WatchFaces/*.watchface,
so the app's automatic bundled-file detection picks new faces up with no
code change).

Requires: Pillow, ffmpeg (for the .mov).
"""

import base64
import colorsys
import io
import json
import os
import plistlib
import subprocess
import sys
import tempfile
import zipfile
from datetime import datetime, timezone

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WATCHFACES_DIR = os.path.join(ROOT, "ios", "WatchFaces")
B64_DIR = os.path.join(ROOT, "binary-assets", "ios", "WatchFaces")
REFERENCE = os.path.join(WATCHFACES_DIR, "solar.watchface")

# face id -> artwork asset (only faces with real artwork can be built).
ARTWORK = {
    "erbil-city": "assets/city/erbil-citadel.webp",
    "sulaymaniyah-city": "assets/city/sulaymaniyah-goyzha.webp",
    "duhok-city": "assets/city/duhok-dam-lake.webp",
    "zakho-city": "assets/city/zakho-delal-bridge.webp",
    "amedi-city": "assets/city/amedi-cliff-town.webp",
    "akre-city": "assets/city/akre-newroz-fire.webp",
    "rawandiz-city": "assets/city/rawandiz-waterfall.webp",
    "korek-city": "assets/city/korek-cable-car.webp",
    "kirkuk-city": "assets/city/kirkuk-citadel.webp",
    "halabja-city": "assets/city/halabja-ahmad-awa.webp",
}

PHOTO_W, PHOTO_H = 384, 480  # crop size in Images.plist (WatchFaceDumper)


def reference_sizes():
    """device_size + snapshot pixel sizes copied from the solar file."""
    with zipfile.ZipFile(REFERENCE) as z:
        metadata = json.loads(z.read("metadata.json"))
        sizes = {}
        for name in ("snapshot.png", "no_borders_snapshot.png"):
            with Image.open(io.BytesIO(z.read(name))) as im:
                sizes[name] = im.size
    return metadata["device_size"], sizes


def crop_to_ratio(im, ratio):
    """Center-crop PIL image to width/height == ratio. Returns (image, box)."""
    w, h = im.size
    if w / h > ratio:
        new_w = int(h * ratio)
        x = (w - new_w) // 2
        box = (x, 0, x + new_w, h)
    else:
        new_h = int(w / ratio)
        y = (h - new_h) // 2
        box = (0, y, w, y + new_h)
    return im.crop(box), box


def rounded(im, radius_ratio=0.18):
    """Apply a rounded-corner alpha mask like the reference snapshots."""
    im = im.convert("RGBA")
    mask = Image.new("L", im.size, 0)
    r = int(min(im.size) * radius_ratio)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, im.width - 1, im.height - 1], r, fill=255)
    im.putalpha(mask)
    return im


def png_bytes(im):
    buf = io.BytesIO()
    im.save(buf, "PNG")
    return buf.getvalue()


def analysis(region):
    """Rough bg/text/shadow stats for one edge strip (Images.plist Analysis)."""
    small = region.convert("RGB").resize((16, 16))
    pixels = list(small.getdata())
    n = len(pixels)
    r = sum(p[0] for p in pixels) / n / 255
    g = sum(p[1] for p in pixels) / n / 255
    b = sum(p[2] for p in pixels) / n / 255
    hue, sat, val = colorsys.rgb_to_hsv(r, g, b)
    return {
        "bgBrightness": val,
        "bgHue": hue,
        "bgSaturation": sat,
        "coloredText": sat > 0.25,
        "complexBackground": True,
        "shadowBrightness": max(0.0, val - 0.4),
        "shadowHue": hue,
        "shadowSaturation": sat,
        "textBrightness": 1.0 if val < 0.6 else 0.0,
        "textHue": hue,
        "textSaturation": 0.0,
        "version": 1,
    }


def make_mov(jpg_path, mov_path):
    """1-second still video matching the JPG (Live Photo 'iris' video)."""
    cmd = [
        "ffmpeg", "-y", "-loop", "1", "-i", jpg_path,
        "-t", "1", "-r", "30",
        "-vf", f"scale={PHOTO_W}:{PHOTO_H}",
        "-c:v", "libx264", "-pix_fmt", "yuv420p",
        "-movflags", "+faststart",
        mov_path,
    ]
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError(f"ffmpeg failed:\n{result.stderr[-2000:]}")


def build(face_id):
    if face_id not in ARTWORK:
        raise SystemExit(f"No artwork mapped for face id {face_id!r}. "
                         f"Known: {', '.join(sorted(ARTWORK))}")
    device_size, sizes = reference_sizes()
    artwork = Image.open(os.path.join(ROOT, ARTWORK[face_id])).convert("RGB")

    # 384x480 photo + original-crop box in source pixels.
    photo, box = crop_to_ratio(artwork, PHOTO_W / PHOTO_H)
    photo = photo.resize((PHOTO_W, PHOTO_H), Image.LANCZOS)

    face = {
        "version": 4,
        "face type": "photos",
        "resource directory": True,
        "customization": {"color": "none", "content": "custom", "position": "top"},
        "complications": {},
    }
    metadata = {
        "version": 2,
        "device_size": device_size,
        "complications_names": {"top": "Off", "bottom": "Off"},
        "complication_sample_templates": {},
        "complications_item_ids": {},
    }

    jpg_name = f"{face_id}.jpg"
    mov_name = f"{face_id}.mov"
    strip = PHOTO_H // 5
    item = {
        "topAnalysis": analysis(photo.crop((0, 0, PHOTO_W, strip))),
        "leftAnalysis": analysis(photo.crop((0, 0, PHOTO_W // 5, PHOTO_H))),
        "bottomAnalysis": analysis(photo.crop((0, PHOTO_H - strip, PHOTO_W, PHOTO_H))),
        "rightAnalysis": analysis(photo.crop((PHOTO_W - PHOTO_W // 5, 0, PHOTO_W, PHOTO_H))),
        "imageURL": jpg_name,
        "irisDuration": 1.0,
        "irisStillDisplayTime": 0.0,
        "irisVideoURL": mov_name,
        "isIris": True,
        # PHAsset local identifier in real files; empty per WatchFaceDumper note.
        "localIdentifier": "",
        "modificationDate": datetime.now(timezone.utc).replace(tzinfo=None),
        "cropH": float(PHOTO_H),
        "cropW": float(PHOTO_W),
        "cropX": 0.0,
        "cropY": 0.0,
        "originalCropH": float(box[3] - box[1]),
        "originalCropW": float(box[2] - box[0]),
        "originalCropX": float(box[0]),
        "originalCropY": float(box[1]),
    }
    images_plist = plistlib.dumps({"imageList": [item], "version": 1},
                                  fmt=plistlib.FMT_BINARY)

    with tempfile.TemporaryDirectory() as tmp:
        jpg_path = os.path.join(tmp, jpg_name)
        mov_path = os.path.join(tmp, mov_name)
        photo.save(jpg_path, "JPEG", quality=92)
        make_mov(jpg_path, mov_path)
        with open(jpg_path, "rb") as fh:
            jpg_data = fh.read()
        with open(mov_path, "rb") as fh:
            mov_data = fh.read()

    entries = {
        "face.json": json.dumps(face).encode(),
        "metadata.json": json.dumps(metadata).encode(),
        "Resources/Images.plist": images_plist,
        f"Resources/{jpg_name}": jpg_data,
        f"Resources/{mov_name}": mov_data,
    }
    for name, size in sizes.items():
        snap, _ = crop_to_ratio(artwork, size[0] / size[1])
        snap = rounded(snap.resize(size, Image.LANCZOS))
        entries[name] = png_bytes(snap)

    os.makedirs(WATCHFACES_DIR, exist_ok=True)
    os.makedirs(B64_DIR, exist_ok=True)
    out_path = os.path.join(WATCHFACES_DIR, f"{face_id}.watchface")
    with zipfile.ZipFile(out_path, "w", zipfile.ZIP_DEFLATED) as z:
        for name in sorted(entries):
            z.writestr(name, entries[name])
    with open(out_path, "rb") as fh:
        data = fh.read()
    b64_path = os.path.join(B64_DIR, f"{face_id}.watchface.b64")
    with open(b64_path, "w") as fh:
        fh.write(base64.b64encode(data).decode())
    print(f"{face_id}: {out_path} ({len(data)} bytes)")
    print(f"{face_id}: {b64_path} ({os.path.getsize(b64_path)} bytes)")
    return out_path


def main(argv):
    # Default: build ONLY erbil-city first, until the user confirms it
    # installs on a real watch. Pass explicit face ids to build more.
    face_ids = argv[1:] or ["erbil-city"]
    for face_id in face_ids:
        build(face_id)
    print("NOTE: undocumented format — not proven to install until tested "
          "on a real iPhone + Apple Watch. User must confirm in Watch app.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
