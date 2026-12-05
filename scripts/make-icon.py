# Regenerates the Sevenfold app icon: a coral origami "7" on kraft paper.
# Needs Pillow (pip install pillow).
# Usage: python3 scripts/make-icon.py   (writes App/Assets.xcassets/AppIcon.appiconset)
import json, os, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops
import random
S = 1024; BOX = (100,100,924,924); R = 185

def mask():
    m = Image.new("L",(S,S),0); ImageDraw.Draw(m).rounded_rectangle(BOX, radius=R, fill=255); return m

def paper(color, seed, strength=12, fibers=True):
    random.seed(seed)
    im = Image.new("RGB",(S,S),color)
    noise = Image.effect_noise((S,S), strength).convert("RGB")
    noise = noise.filter(ImageFilter.GaussianBlur(0.6))
    im = ImageChops.add(ImageChops.subtract(im, Image.new("RGB",(S,S),(strength*4,)*3)), noise, scale=1.0, offset=-128+strength*4)
    if fibers:
        d = ImageDraw.Draw(im)
        for _ in range(260):
            x,y = random.randrange(S), random.randrange(S); l = random.randint(10,40); dx = random.uniform(-1,1)
            c = tuple(max(0,min(255,v+random.randint(-18,10))) for v in color)
            d.line([(x,y),(x+l*dx,y+l*0.4)], fill=c, width=1)
    return im.convert("RGBA")

def background(color, seed=1):
    img = Image.new("RGBA",(S,S),(0,0,0,0))
    sh = Image.new("RGBA",(S,S),(0,0,0,0)); ImageDraw.Draw(sh).rounded_rectangle((100,116,924,940), radius=R, fill=(0,0,0,110))
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(18)))
    img.paste(paper(color, seed), (0,0), mask())
    # soft vignette
    v = Image.new("L",(S,S),0); ImageDraw.Draw(v).rounded_rectangle((140,140,884,884), radius=160, fill=255)
    v = ImageChops.invert(v.filter(ImageFilter.GaussianBlur(90))).point(lambda p: p*0.35)
    dark = Image.new("RGBA",(S,S),(0,0,0,255)); dark.putalpha(ImageChops.multiply(v, mask()))
    img.alpha_composite(dark)
    return img

def facets(polys, seed=5):
    """polys: list of (points, rgb). Returns textured layer with crease highlights."""
    layer = Image.new("RGBA",(S,S),(0,0,0,0))
    for i,(pts,col) in enumerate(polys):
        m = Image.new("L",(S,S),0); ImageDraw.Draw(m).polygon(pts, fill=255)
        tex = paper(col, seed+i, strength=8, fibers=False)
        layer.paste(tex, (0,0), m)
    # crisp crease lines
    d = ImageDraw.Draw(layer)
    for pts,col in polys:
        for a,b in zip(pts, pts[1:]+pts[:1]):
            d.line([a,b], fill=tuple(min(255,c+28) for c in col)+(120,), width=2)
    return layer

def drop(layer, blur=14, off=(8,18), alpha=0.45):
    a = layer.split()[3].point(lambda v: int(v*alpha))
    sh = Image.new("RGBA",(S,S),(40,20,0,0)); sh.putalpha(a)
    out = Image.new("RGBA",(S,S),(0,0,0,0)); out.alpha_composite(sh.filter(ImageFilter.GaussianBlur(blur)), off); out.alpha_composite(layer); return out

KRAFT = (228,208,172)
CORAL = dict(light=(242,104,70), mid=(218,78,48), dark=(166,50,28), deep=(130,36,20))

def seven(c, dx=0, dy=0):
    P = lambda pts: [(x+dx,y+dy) for x,y in pts]
    return [
        (P([(300,280),(705,280),(684,345),(322,345)]), c["light"]),   # bar, upper half
        (P([(322,345),(684,345),(663,410),(344,410)]), c["mid"]),     # bar, lower half (folded under)
        (P([(705,280),(663,410),(612,410)]), c["dark"]),              # corner fold
        (P([(612,410),(663,410),(505,770),(432,770)]), c["light"]),   # stem face
        (P([(612,410),(578,428),(445,742),(432,770)]), c["mid"]),     # stem return
        (P([(432,770),(505,770),(474,812)]), c["deep"]),              # tucked tip
    ]

# A: refined coral 7 on kraft
def a():
    img = background(KRAFT, 1)
    img.alpha_composite(drop(facets(seven(CORAL))))
    return img


if __name__ == "__main__":
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
    out = os.path.join(root, "App", "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(out, exist_ok=True)
    master = a()
    master.save(os.path.join(root, "scripts", "icon-1024.png"))
    images = []
    for pt in [16, 32, 128, 256, 512]:
        for scale in [1, 2]:
            px = pt * scale
            name = f"icon_{pt}x{pt}{'@2x' if scale == 2 else ''}.png"
            master.resize((px, px), Image.LANCZOS).save(os.path.join(out, name))
            images.append({"idiom": "mac", "size": f"{pt}x{pt}", "scale": f"{scale}x", "filename": name})
    with open(os.path.join(out, "Contents.json"), "w") as f:
        json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, f, indent=2)
    print("Wrote", out)
