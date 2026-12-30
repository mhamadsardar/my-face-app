#!/usr/bin/env python3
"""Build Apple Watch Photos .watchface files from app artwork.
Format copied from real Photos.watchface files shared from Watch app
(Series 9 45mm, watchOS 26.6): parmesan bundle face, Images.plist v2
layouts, Resources/base_<UUID>.heic (JPEG data in one real sample).
Undocumented; not proven until tested on watch. User confirms in Watch app.
Default builds erbil-city only. `--all` builds every artwork face plus the
complication presets below; Codemagic runs that at build time, so generated
.watchface files (and their base64) are never committed/pushed. Pass `--b64`
only if base64 copies under binary-assets/ are explicitly wanted.
"""
import base64, io, json, os, plistlib, sys, time, uuid, zipfile
from PIL import Image, ImageDraw
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WATCHFACES_DIR=os.path.join(ROOT,"ios","WatchFaces")
B64_DIR=os.path.join(ROOT,"binary-assets","ios","WatchFaces")
ARTWORK={
 "erbil-city":"assets/city/erbil-citadel.webp",
 "sulaymaniyah-city":"assets/city/sulaymaniyah-goyzha.webp",
 "duhok-city":"assets/city/duhok-dam-lake.webp",
 "zakho-city":"assets/city/zakho-delal-bridge.webp",
 "amedi-city":"assets/city/amedi-cliff-town.webp",
 "akre-city":"assets/city/akre-newroz-fire.webp",
 "rawandiz-city":"assets/city/rawandiz-waterfall.webp",
 "korek-city":"assets/city/korek-cable-car.webp",
 "kirkuk-city":"assets/city/kirkuk-citadel.webp",
 "halabja-city":"assets/city/halabja-ahmad-awa.webp",
 "classic-hewler-lcd":"assets/generated/classic-hewler-lcd.png",
 "classic-zagros-lcd":"assets/generated/classic-zagros-lcd.png",
 "classic-kilim-digital":"assets/generated/classic-kilim-digital.png",
 "classic-newroz-digital":"assets/generated/classic-newroz-digital.png",
 "classic-suli-lcd":"assets/generated/classic-suli-lcd.png",
 "classic-roj-digital":"assets/generated/classic-roj-digital.png",
 "aesthetic-nergiz":"assets/generated/aesthetic-nergiz.png",
 "aesthetic-hinar":"assets/generated/aesthetic-hinar.png",
 "aesthetic-zagros-cream":"assets/generated/aesthetic-zagros-cream.png",
 "aesthetic-hawraman-sage":"assets/generated/aesthetic-hawraman-sage.png",
 "aesthetic-kilim-rose":"assets/generated/aesthetic-kilim-rose.png",
 "aesthetic-chai":"assets/generated/aesthetic-chai.png",
 "comp-hewler-rings":"assets/generated/comp-hewler-rings.png",
 "comp-zagros-gauges":"assets/generated/comp-zagros-gauges.png",
 "comp-roj-dials":"assets/generated/comp-roj-dials.png",
 "comp-kilim-grid":"assets/generated/comp-kilim-grid.png",
 "comp-newroz-arc":"assets/generated/comp-newroz-arc.png",
 "comp-halgurd-gauges":"assets/generated/comp-halgurd-gauges.png",
}
def crop_ratio(im,ratio):
 w,h=im.size
 if w/h>ratio:
  nw=int(h*ratio); x=(w-nw)//2; return im.crop((x,0,x+nw,h))
 nh=int(w/ratio); y=(h-nh)//2; return im.crop((0,y,w,y+nh))
def rounded(im):
 im=im.convert("RGBA"); m=Image.new("L",im.size,0)
 ImageDraw.Draw(m).rounded_rectangle([0,0,im.width-1,im.height-1],int(min(im.size)*0.18),fill=255)
 im.putalpha(m); return im
def png(im):
 b=io.BytesIO(); im.save(b,"PNG"); return b.getvalue()
# Complication descriptors copied exactly from real shared files:
# Calendar+Weather from Photos B318; ActivityRings+Weather temp from Chronograph Pro.
CAL={"app":"com.apple.DateComplicationsHost","descriptor":{"containerBundleIdentifier":"com.apple.DateComplicationsHost","kind":"com.apple.CalendarWidget.CalendarDateComplication","extensionBundleIdentifier":"com.apple.DateComplicationsHost.DateComplications"},"type":56,"extension":"com.apple.DateComplicationsHost"}
WEATHER_COND={"app":"com.apple.weather.watchapp","descriptor":{"containerBundleIdentifier":"com.apple.weather.watchapp","kind":"com.apple.weather.widget.conditions","extensionBundleIdentifier":"com.apple.weather.watchapp.widgets"},"type":56,"extension":"com.apple.weather.watchapp"}
WEATHER_TEMP={"app":"com.apple.weather.watchapp","descriptor":{"containerBundleIdentifier":"com.apple.weather.watchapp","kind":"com.apple.weather.widget.temperature","extensionBundleIdentifier":"com.apple.weather.watchapp.widgets"},"type":56,"extension":"com.apple.weather.watchapp"}
ACTIVITY={"app":"com.apple.ActivityMonitorApp","descriptor":{"containerBundleIdentifier":"com.apple.ActivityMonitorApp","kind":"ActivityRingsComplication","extensionBundleIdentifier":"com.apple.ActivityMonitorApp.ActivityComplication"},"type":56,"extension":"com.apple.ActivityMonitorApp"}
PRESETS={
 "plain":{},
 "info":{"top":("Calendar",CAL,"com.apple.DateComplicationsHost",None),"bottom":("Weather",WEATHER_COND,"com.apple.weather.watchapp",1069513131)},
 "activity":{"top":("Weather",WEATHER_TEMP,"com.apple.weather.watchapp",1069513131),"bottom":("Activity",ACTIVITY,"com.apple.ActivityMonitorApp",1208224953)},
}
# Extra complication-preset files built by --all, in addition to a plain
# file for every face in ARTWORK. (solar/modular are real Apple-shared
# files, not generated here; they stay as small base64 in binary-assets/.)
ALL_PRESETS=[
 ("erbil-city","info"),("erbil-city","activity"),
 ("sulaymaniyah-city","info"),("duhok-city","activity"),
 ("classic-hewler-lcd","info"),("aesthetic-nergiz","info"),
 ("comp-hewler-rings","info"),("comp-zagros-gauges","activity"),
 ("comp-roj-dials","info"),("comp-kilim-grid","activity"),
 ("comp-newroz-arc","info"),("comp-halgurd-gauges","activity"),
]
def build(face_id,preset="plain",write_b64=False):
 if face_id not in ARTWORK: raise SystemExit(f"No artwork for {face_id}")
 art=Image.open(os.path.join(ROOT,ARTWORK[face_id])).convert("RGB")
 uid=str(uuid.uuid4()).upper(); base=f"base_{uid}.heic"
 photo=crop_ratio(art,1272/1536).resize((1272,1536),Image.LANCZOS)
 buf=io.BytesIO(); photo.save(buf,"JPEG",quality=90); img=buf.getvalue()
 layouts=[]
 for scale in range(4):
  layouts.append({"alignment":0,"scale":scale})
  layouts.append({"baseImageName":base,"imageAOTBrightness":0.0,
   "originalCrop":{"origin":{"x":0.0,"y":0.0},"size":{"height":1536.0,"width":1272.0}},
   "timeLayout":{"alignment":0,"scale":scale},"userEdited":True})
 item={"layouts":layouts,"localIdentifier":uid,
  "modificationDate":time.time()-978307200,
  "preferredTimeLayout":{"alignment":0,"scale":3},"presentationSize":[0.0,0.0]}
 face={"analytics id":"parmesan","face type":"bundle",
  "customData":{"0":"plain.plain"},"bundle id":"com.apple.NTKParmesanFaceBundle",
  "resource directory":True,
  "customization":{"numerals":"style 1","content":"manual","typeface":"modern",
   "style":"natural","position":"large",
   "color":{"slots":{"style-color":"plain.plain","time-color":"seasons.spring2015.white"}}},
  "forMigration":False,"version":4}
 comp=PRESETS[preset]
 if comp:
  face["complications"]={k:v[1] for k,v in comp.items()}
 metadata={"device_size":5,
  "complications_bundle_ids":{k:(comp[k][2] if k in comp else "com.apple.nanotimekit.off") for k in ("top","bottom")},
  "complications_item_ids":{k:v[3] for k,v in comp.items() if v[3]},
  "complication_sample_templates":{},
  "complications_names":{k:(comp[k][0] if k in comp else "Off") for k in ("top","bottom")},"version":2}
 entries=[("snapshot.png",png(rounded(crop_ratio(art,761/893).resize((761,893),Image.LANCZOS)))),
  ("metadata.json",json.dumps(metadata,separators=(",",":")).encode()),
  ("face.json",json.dumps(face,separators=(",",":")).encode()),
  ("Resources/",b""),
  ("Resources/Images.plist",plistlib.dumps({"imageList":[item],"version":2},fmt=plistlib.FMT_BINARY)),
  (f"Resources/{base}",img),
  ("no_borders_snapshot.png",png(rounded(crop_ratio(art,594/726).resize((594,726),Image.LANCZOS))))]
 os.makedirs(WATCHFACES_DIR,exist_ok=True)
 if write_b64: os.makedirs(B64_DIR,exist_ok=True)
 out_id=face_id if preset=="plain" else f"{face_id}-{preset}"
 out=os.path.join(WATCHFACES_DIR,f"{out_id}.watchface")
 with zipfile.ZipFile(out,"w",zipfile.ZIP_DEFLATED) as z:
  for name,data in entries:
   zi=zipfile.ZipInfo(name); zi.create_system=3
   zi.external_attr=(0o40755<<16|0x10) if name.endswith("/") else (0o100644<<16)
   z.writestr(zi,data,compress_type=zipfile.ZIP_STORED if name.endswith("/") else zipfile.ZIP_DEFLATED)
 data=open(out,"rb").read()
 if write_b64:
  b64=base64.b64encode(data).decode()
  for old in os.listdir(B64_DIR):
   if old.startswith(f"{out_id}.watchface.b64"): os.remove(os.path.join(B64_DIR,old))
  for i in range(0,len(b64),1000000):  # split parts max 1MB for repo push
   open(os.path.join(B64_DIR,f"{out_id}.watchface.b64.{i//1000000:02d}"),"w").write(b64[i:i+1000000])
 print(out_id,out,len(data)); return out
if __name__=="__main__":
 args=sys.argv[1:]
 write_b64="--b64" in args; args=[a for a in args if a!="--b64"]
 if "--all" in args:
  jobs=[(fid,"plain") for fid in ARTWORK]+ALL_PRESETS
 else:
  jobs=[]
  for arg in args or ["erbil-city"]:
   fid,_,preset=arg.partition(":"); jobs.append((fid,preset or "plain"))
 for fid,preset in jobs: build(fid,preset,write_b64=write_b64)
 print(f"built {len(jobs)} .watchface files")
 print("NOTE: undocumented, test on watch; user confirms in Watch app.")
