"""Pack combat VFX from the original sheets. Run from any working directory.

All crop boxes, breakpoints and pivots refer to the source, never the last export.
Pillow downsamples premultiplied colour before the hard alpha/palette conversion.
"""
from pathlib import Path
import argparse
import hashlib
import numpy as np
from PIL import Image, ImageColor, ImageDraw
from strike_blade_poses import blades, thrusts

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art_source/generated/strike_art"
OUT = ROOT / "resources/fx"
GOLD = "371923 7e311c b95815 f28b19 ffd060 fff1aa fffff2"
RED = "260e22 570e26 96112a cc1425 ff3041 ff8f75 fff2d5 fffff8"
STEEL = "0c0c19 251e32 48364f 715676 988799 c5baca fffff5"
HEAT = "571226 a32416 ee4611 ff8221 ffb732 ffe864 fffecc"
ICE = "131b37 18365d 26639a 4e95bf 83dbec cdf9ff ffffff"
AQUA = "052732 095165 047d85 11b3c2 6be7df dcfaf1 fffffa"
ASH = "1b1423 2c2132 473044 67465a 8d6470"


def compact(im, ramp, cut=113):
    pixels = np.asarray(im)
    palette = np.array([ImageColor.getrgb("#" + h) for h in ramp.split()], dtype=np.int32)
    ink = pixels[:, :, 3] >= cut
    rgb = pixels[ink, :3].astype(np.int32)
    distances = ((rgb[:, None] - palette) ** 2).sum(axis=2)
    out = np.zeros_like(pixels)
    out[ink, :3] = palette[distances.argmin(axis=1)]
    out[ink, 3] = 255
    return Image.fromarray(out)


def tile(im, box, size, ramp):
    return compact(im.crop(box).resize(size, Image.Resampling.BOX), ramp)


def place(page, xy, sprite):
    x, y = xy
    assert sprite.getbbox() and x >= 0 and y >= 0
    assert x + sprite.width <= page.width and y + sprite.height <= page.height
    page.paste(sprite, xy)


def pulses():
    src = Image.open(SOURCE / "pulse.png")
    page = Image.new("RGBA", (192,192))
    for y, (cuts, top, ramp) in enumerate([
        ([0,245,601,931,1261], 0, RED+" "+GOLD+" "+ASH),
        ([0,245,603,930,1261], 308, ASH+" "+HEAT),
        ([0,240,590,944,1261], 612, STEEL+" "+GOLD),
        ([0,304,612,958,1261], 919, AQUA+" "+ICE)
    ]):
        for i in range(4):
            cel = src.crop((cuts[i],top,cuts[i+1],top+301))
            rect = cel.getchannel("A").point(lambda p: 255 if p >= 110 else 0).getbbox()
            w = min(46,round((rect[2]-rect[0])*.14))
            h = min(46,round((rect[3]-rect[1])*.14))
            left = 1 if y < 3 else (48-w)//2
            place(page, (i*48+left,y*48+(48-h)//2), tile(cel,rect,(w,h),ramp))
    return page


# Short contacts have a different silhouette at each beat. Local 24px cells
# are doubled exactly to share the impact atlas without blurring their pixels.
def contact_cells():
    jaw = [
        [(2,3),(8,2),(17,5),(20,8),(15,7),(15,11),(12,6),(7,5),(8,8)],
        [(1,5),(10,4),(19,7),(23,10),(18,9),(17,13),(14,8),(10,8),(10,11),(7,7)],
        [(4,7),(12,8),(18,10),(20,12),(12,11),(9,12),(8,10)],
        [(1,5),(6,6),(11,8),(8,8),(5,7)]
    ]
    sparks = [
        [[(3,12),(10,11),(13,7),(12,12),(15,13),(9,14)]],
        [[(0,12),(10,10),(8,4),(14,9),(23,5),(16,12),(20,15),(13,14),(7,20),(9,14)],
         [(2,6),(5,7),(7,9)],[(18,18),(22,19),(19,16)]],
        [[(3,13),(10,10),(8,14)],[(9,7),(4,2),(8,4)],[(15,9),(22,3),(19,7)],
         [(14,14),(23,16),(19,17)],[(10,16),(5,21),(8,17)]],
        [[(4,4),(6,5),(6,6)],[(19,5),(22,3),(21,5)],[(19,19),(22,19),(21,20)],
         [(3,17),(5,16),(4,18)]]
    ]
    glint = [
        [(0,11),(4,11),(5,9),(5,12),(2,13)],
        [(0,12),(6,9),(8,4),(10,9),(21,10),(8,13),(5,18),(4,13)],
        [(0,12),(9,9),(19,10),(12,11),(8,14),(3,13)],
        [(7,13),(13,11),(18,12),(14,12),(9,14)]
    ]
    for i in range(4):
        tooth = Image.new("RGBA",(24,24))
        ink = ImageDraw.Draw(tooth)
        for sign in (1,-1):
            pts = [(x,y if sign == 1 else 23-y) for x,y in jaw[i]]
            ink.polygon(pts,"#ff8f75","#96112a")
            ink.line(pts[:3],"#fff2d5" if i < 3 else "#cc1425")
        if i in (1,2):
            ink.line([(6,17),(14,11),(22,7)],"#ff3041")
            ink.line([(12,12),(17,10)],"#fff2d5")
        bump = Image.new("RGBA",(24,24))
        ink = ImageDraw.Draw(bump)
        for piece in sparks[i]:
            ink.polygon(piece,"#ffb439","#ed6514")
            ink.line(piece[:2],"#ffec98")
        if i == 1:
            ink.polygon([(6,12),(13,10),(17,9),(14,12),(16,13),(11,13)],"#fffaf2")
        point = Image.new("RGBA",(24,24))
        ink = ImageDraw.Draw(point)
        ink.polygon(glint[i],"#09070d","#433248")
        ink.line(glint[i][:2],"#765780")
        if i in (1,2):
            ink.line([(5,11),(12,10)],"#b095bd")
        for row, sprite in enumerate((tooth,bump,point),4):
            yield i, row, sprite.resize((48,48),Image.Resampling.NEAREST)


def impacts():
    src = Image.open(SOURCE / "hit.png")
    page = Image.new("RGBA",(192,336))
    for j, ramp in enumerate(["263044 53647c 8593a9 c6d3e2 f6fcff b27739",RED,
                              "1d5c4e 3a9672 74cd92 9cf5cd f8fff0",STEEL+" d2cbce f8f1ee"]):
        for i in range(4):
            x = i*314
            place(page,(48*i,48*j),tile(src,(x,j*314,x+314,j*314+314),(48,48),ramp))
    for i, row, chip in contact_cells():
        place(page,(48*i,48*row),chip)
    return page


def shared():
    src = Image.open(SOURCE / "shared.png")
    page = Image.new("RGBA",(320,240))
    for j, ramp in enumerate(["4a4552 a39e9b e8e4dc fffeeb",
                              "1c1b25 1d2a5c 416bd0 96b3df ebf2f1 fdf7ef",
                              "1c1b25 2e2b38 4a4552 531130 ef5c0f f8aa2a fffcfe"]):
        for i in range(4):
            box = (362*i,362*j,362*(i+1),362*(j+1))
            place(page,(80*i,80*j),tile(src,box,(80,80),ramp))
    return page


BUILD = {"strike_impacts": impacts, "strike_blades": blades, "strike_thrusts": thrusts,
         "strike_pulses": pulses, "strike_shared": shared}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    for name, build in BUILD.items():
        atlas = build()
        path = OUT / (name + ".png")
        if args.check:
            if Image.open(path).convert("RGBA").tobytes() != atlas.tobytes():
                raise SystemExit(f"Out of date: {path}")
        else:
            atlas.save(path)
        print(name, atlas.size, hashlib.sha256(atlas.tobytes()).hexdigest()[:12])
