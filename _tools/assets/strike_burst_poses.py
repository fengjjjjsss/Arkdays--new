"""Key drawings and registration for gunpowder, shock dust and Originium.

The master paintings are in art_source/generated/strike_art. Coordinates are
explicit per pose. No procedural glow or synthetic radial breakup is baked in.
The crystal and the grenade bookends are indexed pixel drawings at play size.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageColor, ImageDraw

SOURCE = Path(__file__).resolve().parents[2] / "art_source/generated/strike_art"
FIRE = "1c1b25 2e2b38 4a4552 531130 a12a1e ef5c0f f8aa2a ffe680 fefdfe"
DUST = "2e2b38 4a4552 746976 a39e9b e8e4dc"
GEM = "1c1b25 1d2a5c 416bd0 96b3df ebf2f1 fdf7ef"

# Each brush stamp is a literal block of pixels, with transparent '.' holes.
# x=10, y=15 is the contact. The large near facet leads the parallax.
CRYSTALS = [
    [(4,10, "..........3/.........43/.......3442/.....23453/.222345541/..445553211/2344312...11"),
     (9,10, "1/23/24/134")],
    [(8,4, "......3/.....43/....453/...4552/..34422/.334421/2343321/3433211/442211/5211/41"),
     (3,10, "1/24/1243/.12432/..123443/.23445554322/1...241"),
     (12,11, "....3/..342/.432/32")],
    [(8,0, "......3/.....43/....453/...4452/..34432/.334432/2344311/3443211/432221/32112/211/1"),
     (1,6, "3/243/1443/.2343/.12332/..12211/...11"),
     (13,7, ".....4/..3443/.3342/34211/211"),
     (6,12, "..3/..423..3/...4312/..2311/1..1"), (3,14,"23/1")],
    [(9,0, ".....3/....43/...432/..4322/.43211/3221/11"),
     (8,7, ".2312/3321/321/11"), (0,5, "3/243/1223/.122/..11"),
     (15,5, "...3/.341/321/1"), (3,12, "23/12"), (13,12, ".32/21")],
    [(11,0, "...2/..32/.321/211/1"), (0,5, "2/12/.1"),
     (16,5, "..3/221/1"), (6,9, "12/1")],
]

# The central three poses of the grenade still use the old dark curling flame
# textures directly in SpriteFrames. These are its new entry and exit cels.
GRENADE = [
    [(12,19, "..........2/.....3....53.........5/..3..53..453......65/..45.554.566....665..4/"
             "...456665676656675..54/335566777888877776654433/....356788888886654...3/..3345677777665433/"
             "......335555443......3/...........3"),
     (7,22, "30/330/0333/..030/....3033/.....00"), (33,19, ".....3/...33/..303/.300/03"),
     (12,16, "3/03/.3"), (32,16, ".5/4")],
    [(12,12, "...............3/..............53/.............65/....5.......565.....5/....35....3565....54/"
             ".....554356765...55/..3..35567765..565/..45..567776555654/...655567876666654..34/"
             "...456778887677654455/3..55677888877776554/3456667888888876654/355677888888887654/"
             ".35567788888877665554/..355667788877655443/..43556677766554..33/..03355566665543...3/"
             "....3355565543/.......33433"),
     (9,19, ".3/034/0335/.0355/..0365/..0355/..03567/...0355/...303344/....000334/...33503/......00033"),
     (30,15, "......4/.....35/....33/..303/.3333/3305/3054/05"),
     (28,23, "......34/.....335/.33555/355443/654030/54003/433./003"),
     (13,13, "43/.5"), (9,15, "5"), (36,27, "33/.0"), (22,31, "34")],
    [(9,14, ".03/033/00"), (30,10, "....3/.0333/03..0"), (36,24, "03/034/.30"),
     (15,32, ".03/0033/..00"), (31,33, "03/0"), (21,13,"3"), (10,25,"43"), (24,30,"3")],
]


def pixel_cel(side, palette, stamps):
    im = Image.new("RGBA", (side, side))
    colors = [ImageColor.getrgb("#" + h) + (255,) for h in palette.split()]
    for x, y, ink in stamps:
        for j, line in enumerate(ink.split("/"), y):
            for i, key in enumerate(line, x):
                if key != ".":
                    assert 0 <= i < side and 0 <= j < side
                    im.putpixel((i, j), colors[int(key)])
    return im


def grenade():
    page = Image.new("RGBA", (144, 48))
    for i, stamps in enumerate(GRENADE):
        page.paste(pixel_cel(48, FIRE, stamps), (48 * i, 0))
    return page


def tile(src, bounds, size, ramp):
    """Quantize the original painted crop at the final integer grid."""
    sample = src.crop(bounds).resize(size, Image.Resampling.BOX)
    pixels = np.asarray(sample)
    palette = np.array([ImageColor.getrgb("#" + h) for h in ramp.split()], dtype=np.int32)
    ink = pixels[:, :, 3] >= 114
    rgb = pixels[ink, :3].astype(np.int32)
    distances = ((rgb[:, None] - palette) ** 2).sum(axis=2)
    out = np.zeros_like(pixels)
    out[ink, :3] = palette[distances.argmin(axis=1)]
    out[ink, 3] = 255
    return Image.fromarray(out)


# Crop, output width and height, origin. Lower edges track the point of
# impact until the flame folds in; the last puffs drift up independently.
SMALL = [
    ((1118,516,1395,705), (26,18), (30,26)),
    ((10,792,341,1046), (60,48), (11,9)),
    ((370,768,692,1044), (68,56), (7,6)),
    ((746,771,1040,1043), (64,56), (10,5)),
    ((1112,778,1383,1033), (60,54), (13,2)),
]
LARGE = [
    ((9,178,352,345), (46,22), (16,23)),
    ((366,55,714,345), (58,44), (12,7)),
    ((719,0,1082,345), (72,58), (4,0)),
    ((1089,8,1448,345), (74,60), (3,1)),
    ((4,366,354,703), (76,63), (2,2)),
    ((367,380,714,700), (74,62), (3,1)),
    ((742,380,1061,685), (70,62), (6,0)),
]
SOOT = [
    ((85,576,363,885), (36,39), (16,10)),
    ((480,444,850,885), (60,70), (4,2)),
    ((941,444,1288,885), (56,69), (5,0)),
    ((1435,457,1684,885), (47,68), (9,2)),
]
# The closest bank gets most of the mass. The second, delayed wake uses
# the old thin chipped front so it cannot double the new dust silhouette.
BANK = [
    ((8,19,436,423), (78,75), (1,2)),
    ((445,0,887,442), (80,79), (0,0)),
    ((896,17,1328,425), (80,76), (0,2)),
    ((1332,22,1773,417), (79,73), (1,3)),
]


# Low rolling aprons overlap the bottom of the tall painted plumes. The
# hot slit opens behind the near bank of cinders, then vents on the right.
FOOT = {
    1: [(17,47, "....11......11.....3/..11112211111113333..33333433/..0011122211111003333333343/"
                "....0001111100...03333433/..........00........33"),
        (49,48, "...03.....01111/..033333111110/....33000100")],
    2: [(17,52, ".......3......455............655........43/.......345........67.......865.........554/"
                "....33344555.......775....77655.....5543/..33304444555666666777777777665455444333/"
                "...0003344455566666677777777655444433333/...0000334555566556666777765544333443333/"
                ".....003333444445566666666554330003333/.......0000333334455566555443300...033/"
                ".........000..0333444554433330/...............0000333443330/..................0033330"),
        (12,54, ".1333/011223333/..0111111333/....001111111/.......00011/..........0"),
        (51,54, "....34555554333/...3334554444433/..333344443333333/.....333333300/...033303300/"
                "....000..0"),
        (24,49, "..............7/.............78/.........7..788/...54...5667888/"
                "....555667778887/.....5566677887/.......5556777/.........5667"),
        (33,59, "....665/...554/..54/44"), (14,61, "53/3"), (65,59, "45/4")],
    3: [(13,55, "..........1/.......121111...333/.....1222111333344443/...0112211113334444554/"
                "..001111110003334445554/....00011000033344455555/.......000.0033334444455/"
                ".............000333344/...............0033"),
        (26,56, "......45......666/....34556....6777777/...3455666667777777655555433/"
                "..344455555666677765565543333/.3334455555566666554455333333/"
                "..333445554555555544333333300/...0334444334444443330..0330/"
                "....0333333333333300....00/.....0033...000033/...............0"),
        (47,55, ".....454.....44455554/.........45554444444/......4555444433333/"
                "...455444433333003/..55443333330/..433333000/...03000"),
        (21,51, ".21/1222/11221/0121111/.0111113/..0111334/...01113345/.....0333344/.........333"),
        (15,63, "01/0"), (57,62, "43/4"), (64,60, "53"), (41,66, "4")],
}


def crystal_frame(index, stamps):
    # One lead crystal and two counter-rotating fragments, drawn at 2x play
    # size. Preserve the wide dark and light facets under nearest sampling.
    im = pixel_cel(20, GEM, stamps).resize((40, 40), Image.Resampling.NEAREST)
    pen = ImageDraw.Draw(im)
    colors = ["#" + c for c in GEM.split()]
    def facet(key, points):
        pen.polygon(points, colors[key])

    if index == 0:
        facet(1, [(4,31),(21,27),(32,20),(24,31),(18,34)])
        facet(3, [(3,33),(22,26),(32,20),(25,30),(16,32)])
        facet(5, [(11,32),(19,28),(31,23),(21,31)])
        facet(3, [(13,27),(8,22),(17,26)])
    if index in (1, 2):
        x, y = (29, 8) if index == 1 else (29, 0)
        facet(1, [(x,y+1),(x-2,y+13),(x-12,y+22),(x-10,y+10)])
        facet(2, [(x-3,y+10),(x-10,y+19),(x-8,y+10)])
        facet(3, [(x,y),(x-4,y+11),(x-12,y+16),(x-9,y+9)])
        facet(4, [(x,y),(x-8,y+10),(x-12,y+14),(x-9,y+8)])
        facet(5, [(x,y),(x-4,y+9),(x-6,y+8)])
        facet(2, [(x-5,y+12),(x-10,y+13),(x-8,y+10)])
        if index == 1:
            facet(4, [(5,20),(13,24),(18,30),(11,26)])
            facet(5, [(6,33),(21,29),(33,28),(22,31)])
            facet(3, [(25,26),(35,21),(31,25)])
        else:
            facet(1, [(3,15),(11,20),(15,25),(8,22)])
            facet(3, [(2,12),(10,17),(14,22),(5,18)])
            facet(4, [(2,12),(4,17),(11,20)])
            facet(4, [(27,21),(30,17),(38,14)])
            facet(2, [(17,28),(21,25),(23,29),(21,32)])
    if index == 3:
        facet(2, [(27,0),(26,10),(18,14),(23,6)])
        facet(4, [(27,0),(24,8),(18,12)])
        facet(1, [(17,17),(24,15),(17,22)])
        facet(3, [(17,17),(21,14),(25,15)])
        facet(3, [(0,10),(6,13),(7,17)])
        facet(2, [(31,15),(36,14),(39,10)])
    if index == 4:
        facet(2, [(29,0),(25,7),(22,9)])
        facet(3, [(28,2),(27,6),(22,7)])
    return im.resize((80, 80), Image.Resampling.NEAREST)


def shared():
    powder = Image.open(SOURCE / "powder.png")
    dust = Image.open(SOURCE / "dust.png")
    wake = Image.open(SOURCE / "shared.png")
    page = Image.new("RGBA", (7 * 80, 6 * 80))
    for row, src, mapping, ramp in [
        (0, powder, SMALL, FIRE), (1, powder, LARGE, FIRE),
        (2, dust, SOOT, FIRE), (4, dust, BANK, DUST),
    ]:
        for i, (bounds, size, (x, y)) in enumerate(mapping):
            chip = tile(src, bounds, size, ramp)
            assert chip.getbbox() and x + chip.width <= 80 and y + chip.height <= 80
            page.paste(chip, (80 * i + x, 80 * row + y))
    for i, stamps in FOOT.items():
        page.alpha_composite(pixel_cel(80, FIRE, stamps), (80 * i, 80))
    for i, stamps in enumerate(CRYSTALS):
        page.paste(crystal_frame(i, stamps), (80 * i, 240))
    for i in range(4):
        crop = (362*i, 0, 362*(i+1), 362)
        page.paste(tile(wake, crop, (80, 80), DUST), (80 * i, 400))
    return page
