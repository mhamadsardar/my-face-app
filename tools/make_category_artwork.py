#!/usr/bin/env python3
"""Generate original artwork for Classic Digital / Aesthetic /
Complications categories (Kurdistan variants). All drawn here with PIL;
no brand designs copied. No fake digits/data: watch draws time and
real complications (top/bottom) over the artwork."""
import base64, math, os, random
from PIL import Image, ImageDraw, ImageFont
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT=os.path.join(ROOT,"assets","generated"); W,H=900,1080
B="/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
M="/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf"
S="/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf"
def font(p,s): return ImageFont.truetype(p,s)
def grad(top,bottom):
 im=Image.new("RGB",(W,H))
 for y in range(H):
  t=y/H; im.paste(tuple(int(top[i]+(bottom[i]-top[i])*t) for i in range(3)),(0,y,W,y+1))
 return im
def center(d,y,text,f,fill,spacing=0):
 if spacing:
  widths=[d.textlength(c,font=f) for c in text]; total=sum(widths)+spacing*(len(text)-1); x=(W-total)/2
  for c,w in zip(text,widths): d.text((x,y),c,font=f,fill=fill); x+=w+spacing
 else:
  w=d.textlength(text,font=f); d.text(((W-w)/2,y),text,font=f,fill=fill)
def mountains(d,base,colors,seed=1):
 r=random.Random(seed)
 for i,c in enumerate(colors):
  y=base+i*90; pts=[(0,H),(0,y)]
  for x in range(0,W+100,100): pts.append((x,y-r.randint(40,190)))
  pts.append((W,H)); d.polygon(pts,fill=c)
def sun(d,cx,cy,r,color,rays=21):
 for i in range(rays):
  a=2*math.pi*i/rays
  d.line([cx+math.cos(a)*r*1.15,cy+math.sin(a)*r*1.15,cx+math.cos(a)*r*1.65,cy+math.sin(a)*r*1.65],fill=color,width=10)
 d.ellipse([cx-r,cy-r,cx+r,cy+r],fill=color)
def kilim(d,y0,colors,rows=3):
 for row in range(rows):
  for i in range(6):
   cx=75+i*150; cy=y0+row*110; c=colors[(i+row)%len(colors)]
   d.polygon([(cx,cy-48),(cx+62,cy),(cx,cy+48),(cx-62,cy)],outline=c,width=7)
   d.polygon([(cx,cy-22),(cx+28,cy),(cx,cy+22),(cx-28,cy)],fill=c)
def flower(d,cx,cy,r,petal,core):
 for i in range(8):
  a=2*math.pi*i/8; x=cx+math.cos(a)*r; y=cy+math.sin(a)*r
  d.ellipse([x-r*.62,y-r*.62,x+r*.62,y+r*.62],fill=petal)
 d.ellipse([cx-r*.45,cy-r*.45,cx+r*.45,cy+r*.45],fill=core)
def lcd(d,label,accent,panel=(214,219,196),ink=(35,42,36)):
 d.rounded_rectangle([90,430,810,760],28,fill=panel,outline=accent,width=8)
 d.line([90,540,810,540],fill=ink,width=4); d.line([450,540,450,760],fill=ink,width=4)
 center(d,455,label,font(M,44),ink,6)
 for cx in (270,630): # empty segment bars, no fake numbers
  for i in range(5): d.rounded_rectangle([cx-110+i*46,620,cx-78+i*46,690],6,outline=ink,width=5)
 center(d,790,"KURDISTAN",font(M,40),accent,10)
def gauges(d,accent,colors):
 cx,cy=450,610
 for i,c in enumerate(colors):
  r=300-i*62; d.arc([cx-r,cy-r,cx+r,cy+r],start=130,end=410,fill=c,width=34)
 for i in range(12):
  a=math.radians(i*30); d.line([cx+math.cos(a)*330,cy+math.sin(a)*330,cx+math.cos(a)*355,cy+math.sin(a)*355],fill=(230,230,230),width=6)
 sun(d,cx,cy,58,accent)
def save(im,name):
 os.makedirs(OUT,exist_ok=True); p=os.path.join(OUT,name+".png"); im.save(p,optimize=True)
 # split b64 for repo push (max 1MB parts), restored by Codemagic
 b64=base64.b64encode(open(p,"rb").read()).decode()
 d=os.path.join(ROOT,"binary-assets","assets","generated"); os.makedirs(d,exist_ok=True)
 for old in os.listdir(d):
  if old.startswith(name+".png.b64"): os.remove(os.path.join(d,old))
 for i in range(0,len(b64),1000000):
  open(os.path.join(d,f"{name}.png.b64.{i//1000000:02d}"),"w").write(b64[i:i+1000000])
 print(name,os.path.getsize(p))

def classic():
 specs=[("classic-hewler-lcd",(8,10,14),(20,28,38),(64,196,255),"HEWLÊR"),
  ("classic-zagros-lcd",(10,14,10),(24,38,28),(255,193,7),"ZAGROS"),
  ("classic-kilim-digital",(24,10,16),(52,18,28),(239,83,80),"KILIM"),
  ("classic-newroz-digital",(20,8,36),(64,20,20),(255,138,0),"NEWROZ"),
  ("classic-suli-lcd",(8,16,34),(16,32,64),(144,202,249),"SILÊMANÎ"),
  ("classic-roj-digital",(6,32,24),(10,54,38),(255,196,0),"ROJ")]
 for name,top,bottom,accent,label in specs:
  im=grad(top,bottom); d=ImageDraw.Draw(im)
  if "kilim" in name: kilim(d,300,[(239,83,80),(255,193,7),(0,150,90)],1)
  elif "roj" in name or "newroz" in name: sun(d,450,330,62,accent)
  else: mountains(d,300,[(30,44,60),(20,32,46)],hash(name)%99)
  lcd(d,label,accent); save(im,name)
def aesthetic():
 specs=[("aesthetic-nergiz",(246,238,220),(232,220,192),(183,121,31),"NERGIZ"),
  ("aesthetic-hinar",(250,232,226),(240,205,198),(183,28,48),"HINAR"),
  ("aesthetic-zagros-cream",(244,238,226),(224,214,196),(120,96,64),"ZAGROS"),
  ("aesthetic-hawraman-sage",(226,234,220),(196,212,190),(70,110,80),"HAWRAMAN"),
  ("aesthetic-kilim-rose",(248,230,226),(236,200,196),(160,70,80),"KILIM"),
  ("aesthetic-chai",(240,230,214),(222,204,176),(146,96,40),"CHAI")]
 for name,top,bottom,accent,label in specs:
  im=grad(top,bottom); d=ImageDraw.Draw(im)
  if "nergiz" in name:
   for x,y,r in [(220,560,70),(450,680,95),(680,560,70),(330,860,55),(580,870,55)]: flower(d,x,y,r,(255,253,245),(255,193,7))
  elif "hinar" in name:
   d.ellipse([300,500,600,820],fill=(165,25,45)); d.polygon([(400,520),(450,430),(500,520)],fill=(90,40,30))
   for x,y in [(390,620),(470,580),(520,680),(430,730),(360,720)]: d.ellipse([x-26,y-26,x+26,y+26],fill=(255,120,140))
  elif "kilim" in name: kilim(d,560,[(160,70,80),(200,150,90),(110,130,110)],3)
  elif "chai" in name:
   d.polygon([(340,520),(560,520),(520,840),(380,840)],outline=accent,width=10)
   d.polygon([(355,600),(545,600),(520,820),(380,820)],fill=(196,110,30))
   d.arc([300,830,600,930],0,180,fill=accent,width=8)
  else:
   mountains(d,560,[(180,168,150),(150,140,124),(116,104,88)],7); sun(d,680,470,52,(255,193,7))
  center(d,930,label,font(S,52),accent,14); save(im,name)
def complications():
 specs=[("comp-hewler-rings",(5,8,16),(10,18,34),(255,183,77),"HEWLÊR"),
  ("comp-zagros-gauges",(6,14,12),(12,30,26),(0,229,160),"ZAGROS"),
  ("comp-roj-dials",(8,20,16),(14,40,30),(255,196,0),"ROJ"),
  ("comp-kilim-grid",(18,8,14),(40,16,28),(239,83,80),"KILIM"),
  ("comp-newroz-arc",(16,6,32),(48,16,24),(255,138,0),"NEWROZ"),
  ("comp-halgurd-gauges",(10,18,30),(20,36,54),(225,245,254),"HALGURD")]
 for name,top,bottom,accent,label in specs:
  im=grad(top,bottom); d=ImageDraw.Draw(im)
  if "kilim" in name: kilim(d,940,[(239,83,80),(255,193,7),(0,150,90)],1)
  if "grid" in name:
   for x in (110,450,790):
    for y in (470,760): d.rounded_rectangle([x-130,y-110,x+130,y+110],24,outline=accent,width=6)
   sun(d,450,615,54,accent)
  else: gauges(d,accent,[accent,(0,176,255),(0,229,160),(255,82,82)])
  center(d,950,label,font(B,46),(245,245,245),12); save(im,name)
if __name__=="__main__": classic(); aesthetic(); complications()
