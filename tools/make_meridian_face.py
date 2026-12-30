#!/usr/bin/env python3
"""Build ios/WatchFaces/meridian.watchface (blackcomb/Meridian, 4 subdials)
referencing our own complications: steps/heart/battery/weather.
Requires MyFacesWatch app installed on watch, else Watch app shows
'Complications Not Available'."""
import json, pathlib, zipfile
from PIL import Image, ImageDraw
root = pathlib.Path(__file__).resolve().parent.parent
out = root / "ios/WatchFaces/meridian.watchface"
APP = "com.mohammed.myfaces.watchkitapp"
EXT = APP + ".watchkitextension"
slots = {"subdial left": ("steps", "Steps"), "subdial top": ("heart", "Heart Rate"),
         "subdial right": ("battery", "Battery"), "subdial bottom": ("weather", "Weather")}
face = {"customization": {"color": "multicolor", "style": "style 1"},
        "analytics id": "blackcomb", "face type": "blackcomb",
        "forMigration": False, "version": 4,
        "complications": {k: {"app": APP, "extension": APP, "type": 56,
            "descriptor": {"containerBundleIdentifier": APP, "kind": kind,
                           "extensionBundleIdentifier": EXT}}
            for k, (kind, _) in slots.items()}}
meta = {"device_size": 5, "version": 2, "complications_item_ids": {},
        "complication_sample_templates": {},
        "complications_bundle_ids": {k.replace(" ", "-"): APP for k in slots},
        "complications_names": {k.replace(" ", "-"): name for k, (_, name) in slots.items()}}

def snap(w, h):
    im = Image.new("RGBA", (w, h), (0, 0, 0, 255)); d = ImageDraw.Draw(im)
    cx, cy = w // 2, h // 2
    for dx, dy in [(0, -h//4), (-w//4, 0), (w//4, 0), (0, h//4)]:
        r = w // 9; d.ellipse([cx+dx-r, cy+dy-r, cx+dx+r, cy+dy+r], fill=(40, 40, 40, 255))
    d.line([cx, cy, cx, cy - h//3], fill=(255, 255, 255, 255), width=6)
    d.line([cx, cy, cx + w//4, cy - h//6], fill=(255, 255, 255, 255), width=6)
    import io; b = io.BytesIO(); im.save(b, "PNG"); return b.getvalue()

out.parent.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("snapshot.png", snap(761, 893))
    z.writestr("metadata.json", json.dumps(meta))
    z.writestr("face.json", json.dumps(face))
    z.writestr("no_borders_snapshot.png", snap(594, 726))
print("built", out, out.stat().st_size)
