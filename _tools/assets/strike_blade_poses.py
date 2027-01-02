"""Hand-placed blade key poses, in pixels relative to the wrist at (0, 64).

The game only selects a pose and sets the aim / reach. No radial sampling,
rasterized circles or effect geometry is built during play.
"""
from PIL import Image, ImageDraw

# Left-to-right: tip, short cut, contact, follow-through, full cut, two
# wider sword poses and a chipped trailing edge. Each pair lists the sharp
# cutting edge and the deliberately uneven back edge in reverse order.
POSES = [
    ([(61,-11),(63,-4),(63,4),(62,11)],
     [(61,2),(62,-3)]),
    ([(59,-22),(62,-14),(63,-6),(63,8),(61,16),(59,22)],
     [(60,12),(59,7),(60,3),(59,-7),(60,-6),(61,-12)]),
    ([(55,-32),(60,-21),(62,-14),(63,-6),(63,7),(61,17),(58,25),(54,32)],
     [(57,23),(57,15),(56,11),(58,14),(57,2),(56,-8),(59,-4),(58,-17)]),
    ([(49,-40),(55,-32),(59,-23),(62,-14),(63,-5),(63,9),(61,17),(58,26),(53,35),(48,41)],
     [(53,30),(54,21),(53,15),(55,19),(54,8),(53,2),(53,-10),(57,-3),(55,-17),(53,-27)]),
    ([(41,-49),(50,-40),(57,-29),(61,-19),(63,-8),(63,8),(61,18),(57,28),(50,39),(41,49)],
     [(47,39),(50,30),(52,20),(51,14),(53,18),(51,5),(52,-7),(51,-15),(55,-6),(52,-23),(49,-32),(50,-29)]),
    ([(39,-51),(47,-44),(55,-33),(60,-22),(63,-9),(63,8),(61,19),(56,30),(49,41),(39,51)],
     [(46,40),(50,30),(50,24),(52,19),(50,12),(52,14),(50,5),(50,-8),(53,-4),(50,-21),(47,-30),(48,-31)]),
    ([(28,-57),(40,-50),(49,-41),(57,-29),(61,-18),(63,-8),(63,8),(61,18),(57,29),(50,40),(40,50),(28,57)],
     [(38,48),(46,36),(49,24),(48,19),(51,22),(49,11),(50,1),(49,-12),(53,-5),(49,-21),(45,-33),(45,-31),(39,-43)]),
    ([(40,-50),(50,-40),(57,-29),(62,-15),(63,-6),(63,5),(60,21),(55,31),(46,44),(40,50)],
     [(48,36),(53,25),(55,12),(54,2),(57,6),(56,-6),(55,-20),(52,-29)]),
]

# The bayonet has a heavier, continuous black belly. Preserve the two points
# of the old lens even as its upper edge sheds short slivers on recovery.
BAYONET_BACKS = [
    [(62,4),(62,-4)],
    [(61,12),(61,3),(61,-10)],
    [(57,22),(58,12),(58,-1),(58,-12),(57,-22)],
    [(52,29),(54,13),(54,-1),(55,-4),(54,-6),(54,-16),(52,-30)],
    [(47,35),(49,27),(50,17),(51,13),(50,9),(50,-6),(51,-20),(48,-30),(46,-39)],
    [(45,38),(48,29),(49,23),(49,13),(51,4),(49,10),(49,-7),(48,-22),(45,-35)],
    [(38,42),(43,27),(45,13),(45,-1),(46,-6),(44,-20),(42,-33),(37,-44)],
    [(46,39),(52,25),(53,8),(55,-2),(53,1),(53,-19),(48,-35)],
]


def black_pose(index, outside):
    im = Image.new("RGBA", (64,128))
    ink = ImageDraw.Draw(im)
    outline = [(x,y+64) for x,y in outside + BAYONET_BACKS[index]]
    ink.polygon(outline, "#09070d", "#433248")
    if index >= 2:
        ink.line([(60,46),(62,57),(62,67),(61,76)], "#231b2d")
        ink.line([(61,51),(62,56),(62,59)], "#664873")
    if index >= 3:
        ink.polygon([(53,35),(57,43),(59,55),(56,50)], "#181021")
        ink.line([(56,84),(54,92),(51,97)], "#433248")
    if index >= 4:
        ink.line([(44,21),(49,27),(51,31)], "#664873")
        ink.polygon([(43,28),(47,40),(47,48),(45,39)], "#433248")
        ink.line([(46,95),(43,103)], "#231b2d")
    if index == 7:
        ink.polygon([(46,32),(60,47),(53,43),(52,49)], (0,0,0,0))
        ink.polygon([(47,86),(63,73),(59,80),(47,90)], (0,0,0,0))
        ink.line([(51,83),(57,78)], "#664873")
    return im


# Colors indexed from the outer edge through the shadow, body and reflected light.
RAMPS = (
    "ff6e29 ba421e fff5d4 ffb04f fffff0",  # ivory knife
    "cc0a17 790d22 ff3847 e21b30 ff6460",  # sprint and execution
    "433248 231b2d 09070d 181021 664873",  # black bayonet
    "ecf4ff 242130 97a3bb 58617b ffffff",  # shared steel
    "372933 230f21 cc2126 77132b f34336",  # centurion
    "ff5724 852434 ffd999 f67532 fff5db",  # allied sweep
)


def draw_pose(index, style):
    im = Image.new("RGBA", (64, 128))
    edge, shadow, body, half, light = ["#" + s for s in RAMPS[style].split()]
    ink = ImageDraw.Draw(im)
    def line(path, color, width=1):
        ink.line([(x,y+64) for x,y in path], fill=color, width=width)
    def patch(path, color):
        ink.polygon([(x,y+64) for x,y in path], fill=color)
    outside, inside = POSES[index]
    if style == 2:
        return black_pose(index, outside)
    patch(outside + inside, body)
    line([outside[-1]] + inside + [outside[0]], shadow)
    line(outside, edge, 2 if style in (0,1) else 1)
    if index >= 2:
        line([(60,-19),(62,-8),(62,6),(60,16)], half)
        line([(61,-13),(62,-7),(62,-1)], light)
    if index >= 3:
        patch([(51,-31),(55,-24),(58,-12),(55,-17)], half)
        patch([(57,12),(55,24),(51,31),(54,21)], half)
        line([(59,18),(57,25),(54,30)], light)
        # Broken, tapered backwash.
        patch([(47,-28),(50,-17),(50,-10),(48,-16)], half)
        line([(46,28),(49,21),(49,18)], edge)
        line([(45,32),(44,34)], light)
    if index >= 4:
        line([(43,-44),(48,-38),(53,-30)], light)
        line([(40,-40),(44,-34)], half, 2)
        line([(43,39),(41,42)], edge)
    if index == 7:
        patch([(50,-13),(63,-22),(61,-16),(52,-8)], (0,0,0,0))
        patch([(49,32),(60,23),(58,27),(48,36)], (0,0,0,0))
        line([(51,-5),(52,2)], half, 2)
    return im


def blades():
    page = Image.new("RGBA", (512, 128*len(RAMPS)))
    for style in range(len(RAMPS)):
        for i in range(8):
            page.paste(draw_pose(i,style), (64*i,128*style))
    return page


def silver_thrust(phase):
    # Steel crest at one third of the length, then a taper into the point.
    chip = Image.new("RGBA",(96,32))
    ink = ImageDraw.Draw(chip)
    silhouettes = [
        [(3,17),(31,10),(60,14),(95,15),(55,18),(35,21),(17,17)],
        [(0,16),(22,12),(12,8),(35,9),(72,14),(95,15),(49,20),(29,23),(32,19)],
        [(2,13),(25,14),(15,10),(45,12),(95,15),(56,18),(33,21),(16,20),(30,18)],
        [(4,15),(23,12),(48,14),(95,15),(58,17),(29,19),(36,17)]
    ]
    ink.polygon(silhouettes[phase],"#a5b7cd","#4a566a")
    ink.polygon([(11,16),(34,13),(95,15),(40,17)],"#f9fcff")
    if phase in (1,2):
        ink.polygon([(6,5),(25,6),(46,10),(21,8)],"#7487a2")
        ink.line([(14,25),(36,23),(55,20)],"#cedaeb")
        ink.line([(27,11),(36,12),(39,13)],"#ffffff")
        ink.line([(8,22),(16,21)],"#65788e")
    if phase == 3:
        ink.polygon([(22,19),(34,11),(40,11),(29,20)], (0,0,0,0))
        ink.polygon([(64,18),(73,12),(75,13),(72,20)], (0,0,0,0))
    return chip


def thrusts():
    # Point at x=95, open twin tails at x=0. Keep both rails of the swept blade.
    page = Image.new("RGBA",(384,96))
    # The old hit sweep is a stretched crescent, with a broad, rounded nose.
    edges = [(0,0),(29,2),(49,4),(64,6),(76,8),(87,10),(93,13),(95,15),
             (95,16),(93,18),(87,21),(76,23),(64,25),(49,27),(29,29),(0,31)]
    backs = [
        [(31,26),(56,21),(71,17),(71,14),(60,11),(38,6)],
        [(27,27),(50,23),(42,23),(63,18),(66,16),(63,13),(43,8),(49,9),(26,4)],
        [(26,28),(45,24),(33,25),(55,20),(61,17),(62,14),(55,11),(34,7),(48,9),(26,4)],
        [(33,27),(61,22),(73,19),(78,16),(75,13),(67,11),(42,6)],
    ]
    for row in range(2):
        for i, back in enumerate(backs):
            chip = Image.new("RGBA",(96,32))
            d = ImageDraw.Draw(chip)
            edge, shade, core, mid, light = ["#"+s for s in RAMPS[row].split()]
            d.polygon(edges + back, fill=core, outline=edge)
            d.line([(25,3),(54,6),(74,9),(87,12),(91,16)],fill=mid)
            d.line([(34,27),(58,24),(80,20),(88,16)],fill=light)
            if i in (1,2):
                d.line([(55,12),(68,15),(60,15)],fill=shade)
                d.line([(64,17),(58,19),(55,20)],fill=mid)
            if i == 3:
                d.polygon([(29,0),(44,0),(60,13),(53,13)],fill=(0,0,0,0))
                d.polygon([(49,30),(70,17),(63,31)],fill=(0,0,0,0))
            page.paste(chip,(96*i,32*row))
    for i in range(4):
        page.paste(silver_thrust(i),(96*i,64))
    return page
