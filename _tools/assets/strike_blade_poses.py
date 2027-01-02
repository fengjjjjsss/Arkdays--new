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


# Colors indexed from the outer edge through the shadow, body and reflected light.
RAMPS = (
    "ff6e29 ba421e fff5d4 ffb04f fffff0",  # ivory knife
    "cc0a17 790d22 ff3847 e21b30 ff6460",  # sprint and execution
    "433248 231b2d 09070d 181021 664873",  # black bayonet
    "ecf4ff 242130 97a3bb 58617b ffffff",  # shared steel
    "372933 230f21 cc2126 77132b f34336",  # centurion
    "ff5724 852434 ffd999 f67532 fff5db",  # allied sweep
    "edf9ff 203043 bccedf 6585a5 ffffff",  # blue-white, bright leading bevel
    "e1f5ed 25313a 9eb5b2 586f72 ffffff",  # green-white, broad impact plane
)



CLEAR = (0,0,0,0)
KNIFE, RED, BLACK, STEEL, HEAVY, ALLY, BLUE, GREEN = range(8)


def draw_pose(index, style):
    # Positive y leads the swing. Columns 7–9 lose the heel, belly and tip in order.
    im = Image.new("RGBA", (64,128))
    ink = ImageDraw.Draw(im)
    edge, shadow, body, half, light = ["#" + s for s in RAMPS[style].split()]

    def line(path, color, width=1):
        ink.line([(x,y+64) for x,y in path], fill=color, width=width)

    def patch(path, color):
        ink.polygon([(x,y+64) for x,y in path], fill=color)

    if index == 9:
        # A broken glancing reflection travels on the tangent after the broad cut.
        patch([(59,22),(54,34),(46,43),(52,34)], edge)
        line([(55,32),(51,38),(46,43)], light)
        if style in (RED, BLACK, HEAVY):
            patch([(60,4),(61,13),(58,19)], half)
            line([(61,8),(60,14)], light)
        else:
            line([(44,44),(39,48)], half)
        return im
    if index == 8:
        patch([(62,4),(60,21),(55,31),(48,40),(41,48),(50,34),(55,21)], body)
        line([(62,4),(60,21),(55,31),(48,40),(41,48)], edge, 2)
        line([(59,21),(55,30),(52,34)], light)
        patch([(55,9),(61,3),(61,9),(57,14)], half)
        patch([(52,-25),(58,-16),(60,-8),(56,-13)], edge)
        if style in (RED, BLACK, HEAVY):
            patch([(45,35),(52,18),(50,29)], half)
            line([(52,20),(49,29)], light)
        return im
    outside, inside = POSES[index]
    if style == BLACK:
        inside = BAYONET_BACKS[index]
    elif style in (HEAVY, GREEN, RED):
        # Wider reverse bevels and a square heel for the two-handed cleaver.
        if index >= 3:
            inside = {
                HEAVY: [(49,34),(47,20),(51,21),(47,10),(47,-17),(51,-11),(48,-28)],
                GREEN: [(49,36),(47,21),(49,7),(46,-5),(49,-18),(47,-30)],
                RED: [(50,34),(53,20),(49,9),(51,12),(49,-3),(54,2),(50,-16),(49,-27)],
            }[style]
        elif index == 2:
            inside = [(56,19),(53,4),(55,6),(54,-9),(57,-14),(56,-21)]
        else:
            inside = [(x-1,y) for x,y in inside]
    elif style in (BLUE, ALLY, KNIFE):
        inside = [(min(x + (2 if style == ALLY else 1), 62),y) for x,y in inside]
    patch(outside + inside, body)
    line([outside[-1]] + inside + [outside[0]], shadow)
    line(outside, edge, 2 if style in (KNIFE, RED, ALLY) else 1)
    if index < 2:
        if style == BLACK:
            line([(62,1),(62,7),(61,10)], light)
        else:
            line([(62,-4),(62,4),(61,10)], light)
            if index == 1:
                line([(58,-13),(57,-7),(57,-2)], half)
                patch([(58,2),(62,10),(61,14)], light)
        return im

    if style == BLACK:
        # Keep the black mass uninterrupted. Purple lives at the advancing edge.
        patch([(57,-15),(59,-7),(59,7),(58,5)], half)
        line([(62,7),(60,16),(58,22)], light)
        if index >= 3:
            patch([(54,-16),(57,-4),(55,-6),(55,8),(53,2)], half)
            line([(54,11),(54,17),(52,24)], edge)
            line([(56,26),(52,33)], light)
        if index >= 4:
            patch([(50,-25),(53,-19),(56,1),(51,-11)], half)
            patch([(48,30),(53,19),(51,27)], edge)
            line([(51,31),(46,39)], half, 2)
    elif style == HEAVY:
        patch([(57,-20),(59,-5),(56,3),(56,12),(53,3)], half)
        line([(60,14),(57,24),(54,29)], light, 2)
        if index >= 3:
            patch([(48,-25),(56,-16),(56,-6),(51,-10),(53,0),(48,-4)], shadow)
            patch([(48,13),(55,19),(53,28),(49,32)], half)
            patch([(45,-13),(45,0),(42,-6),(42,-15)], half)
    elif style == RED:
        patch([(56,-18),(60,-6),(59,11),(55,0)], half)
        patch([(61,2),(61,13),(56,24),(59,11)], light)
        if index >= 3:
            patch([(49,-24),(55,-15),(55,-3),(51,-9)], shadow)
            patch([(51,6),(56,17),(52,27),(53,18)], half)
            patch([(43,-24),(48,-14),(49,-8),(45,-12)], half)
            patch([(47,15),(50,21),(46,30)], shadow)
    elif style == ALLY:
        patch([(57,-17),(60,-9),(61,1),(58,-5)], half)
        line([(60,-17),(62,-9),(62,-5)], light, 2)
        line([(60,12),(57,23),(54,29)], light, 2)
        if index >= 3:
            patch([(48,14),(51,21),(47,31)], half)
            line([(49,25),(45,33)], light)
            patch([(46,-20),(51,-10),(52,-3)], edge)
    else:
        # Hard cold facets on the heel. The light seam moves past the target.
        patch([(57,-15),(61,-5),(59,9),(56,-4)], half)
        if index >= 3:
            patch([(52,-20),(57,-10),(57,2),(55,-3),(54,7)], half)
            if style == GREEN:
                patch([(49,-17),(55,-6),(58,12),(52,23),(48,16),(52,6)], half)
                patch([(48,10),(55,23),(49,32)], edge)
                line([(42,-19),(45,-12),(45,-5)], body, 2)
            elif style == BLUE:
                patch([(51,31),(59,12),(58,23),(54,30)], light)
                line([(48,26),(45,34),(40,40)], edge, 2)
                patch([(48,-26),(52,-18),(53,-10)], half)
            elif style == STEEL:
                patch([(51,-22),(57,-10),(56,-6),(52,-12)], shadow)
                patch([(49,8),(55,17),(51,26)], half)
                line([(48,21),(44,29)], shadow, 2)
            else:
                patch([(47,-26),(51,-17),(52,-11)], half)
                line([(48,18),(47,24),(44,29)], edge)
            patch([(47,-16),(58,-3),(53,-6),(48,-8)], CLEAR)
            line([(51,10),(56,15)], CLEAR)
        if index == 2:
            line([(61,-10),(62,2),(61,9)], light, 2)
        else:
            line([(61,6),(59,17),(55,26)], light, 2)
    if index >= 4:
        if style != BLACK:
            patch([(40,-45),(47,-36),(49,-29),(44,-36)], half)
            line([(47,37),(43,43)], edge, 2)
        if style in (RED, HEAVY):
            patch([(41,-34),(55,-18),(49,-20)], CLEAR)
            patch([(43,27),(56,18),(50,25)], CLEAR)
    if index == 7:
        patch([(26,-58),(64,-58),(64,-33),(46,-20),(25,-22)], CLEAR)
        patch([(40,-22),(63,-5),(64,0),(46,-9)], CLEAR)
        if style in (RED, BLACK, HEAVY):
            patch([(41,30),(62,10),(59,17),(42,34)], CLEAR)
        line([(51,-31),(56,-24),(58,-19)], edge)
    return im


def bayonet_fleck(phase):
    # Local to the muzzle. Broken chips point towards the outer cut across open air.
    im = Image.new("RGBA",(64,128))
    ink = ImageDraw.Draw(im)
    if phase == 0:
        ink.polygon([(0,67),(10,59),(28,58),(39,51),(35,62),(16,68)], "#231b2d")
        ink.line([(5,64),(16,68),(31,64)], "#664873", 5)
        ink.polygon([(44,53),(55,50),(63,42),(57,52)], "#664873")
    else:
        ink.polygon([(0,65),(19,58),(37,44),(35,59),(27,67),(12,72)], "#09070d")
        ink.polygon([(5,66),(18,63),(34,52),(25,63)], "#433248")
        ink.line([(9,71),(24,68),(33,61)], "#664873", 5)
        ink.polygon([(40,54),(44,41),(59,33),(53,42)], "#433248")
        ink.line([(42,55),(54,43)], "#664873", 4)
    return im


def blades():
    page = Image.new("RGBA", (64*12, 128*len(RAMPS)))
    for style in range(len(RAMPS)):
        for i in range(10):
            page.paste(draw_pose(i,style), (64*i,128*style))
    for i in range(2):
        page.paste(bayonet_fleck(i), (64*(10+i),128*BLACK))
    # The diagonal bite opens when the second stroke crosses the first.
    cut = draw_pose(4, RED)
    ink = ImageDraw.Draw(cut)
    ink.polygon([(43,74),(64,58),(64,66),(46,82)], CLEAR)
    ink.line([(51,75),(59,69)], "#ff6460", 2)
    page.paste(cut, (64*10,128*RED))
    spark = Image.new("RGBA",(64,128))
    ink = ImageDraw.Draw(spark)
    ink.polygon([(4,50),(29,59),(47,40),(37,62),(60,76),(34,69),(18,87),(26,66)], "#e21b30")
    ink.polygon([(16,55),(32,62),(41,51),(35,64),(48,71),(32,67),(24,76),(29,65)], "#ff6460")
    ink.polygon([(28,64),(33,60),(36,65),(31,68)], "#ffe3c9")
    page.paste(spark, (64*11,128*RED))
    return page

def silver_thrust(phase):
    chip = Image.new("RGBA",(96,32))
    ink = ImageDraw.Draw(chip)
    silhouettes = [
        [(0,17),(24,12),(54,15),(95,15),(40,18),(20,20)],
        [(0,17),(23,13),(15,10),(35,11),(65,14),(95,15),(45,19),(22,21),(31,18)],
        [(0,14),(26,14),(14,10),(45,12),(95,15),(56,18),(27,21),(36,18)],
        [(3,15),(27,12),(53,14),(95,15),(60,17),(33,19),(39,17)],
        [(16,15),(47,13),(95,15),(58,17),(24,18)],
        [(35,15),(57,14),(95,15),(65,16),(44,17)],
    ]
    ink.polygon(silhouettes[phase],"#a5b7cd","#4a566a")
    ink.polygon([(10+phase*9,16),(45+phase*4,14),(95,15),(47+phase*4,17)],"#f9fcff")
    if phase in (1,2,3):
        ink.polygon([(9,8),(24,9),(36,12),(21,11)],"#7487a2")
        ink.line([(17,23),(32,21),(51,19)],"#cedaeb")
        ink.line([(29,12),(36,13),(40,13)],"#ffffff")
    if phase >= 3:
        ink.polygon([(22,19),(34,11),(40,11),(29,20)], CLEAR)
        ink.polygon([(54,18),(65,12),(68,12),(60,20)], CLEAR)
    return chip


def thrust_pose(phase, style):
    # The upper, far rail is a broken shadow. The near edge carries the light.
    chip = Image.new("RGBA",(96,32))
    d = ImageDraw.Draw(chip)
    edge, shade, core, mid, light = ["#"+s for s in RAMPS[style].split()]
    # The two flanks run almost flat until they turn around a blunt nose.
    far = [(0,0),(25,0),(49,1),(67,2),(78,4),(86,6),(92,9),(94,12),(95,15)]
    near = [(95,16),(94,19),(92,21),(88,24),(81,26),(72,28),
            (61,29),(47,30),(28,31),(0,31)]
    # Each reverse bevel rolls back from the tip at a different rate.
    backs = [
        [(39,29),(64,26),(79,23),(88,19),(90,15),(87,11),(77,7),(62,4),(29,1)],
        [(31,29),(59,26),(74,22),(84,18),(86,14),(82,10),(71,6),(57,4),(22,1)],
        [(29,29),(52,26),(68,23),(80,18),(82,15),(79,11),(70,7),(53,4),(19,1)],
        [(25,29),(48,26),(64,23),(76,19),(80,15),(78,11),(69,7),(52,4),(18,1)],
        [(39,29),(60,26),(76,22),(85,17),(85,13),(75,8),(57,4),(25,1)],
        [(42,29),(66,26),(82,22),(89,17),(89,13),(82,9),(69,6),(35,2)],
    ]
    d.polygon(far+near+backs[phase],shade)
    d.line(far,mid if style == KNIFE else edge)
    d.polygon([(0,31),(39,29),(66,25),(81,21),(88,16),(89,13),(93,11),(95,15)]+near,edge)
    if style == RED:
        d.polygon([(20,30),(46,26),(64,21),(75,21),(58,26)],mid)
        d.polygon([(66,5),(81,7),(89,12),(80,10)],edge)
    if phase == 0:
        d.polygon([(51,29),(73,25),(86,20),(91,15),(94,14),(92,20),(82,25),(67,28)],core)
    else:
        d.polygon([(36,30),(60,26),(73,22),(84,18),(89,13),(93,13),(93,18),
                   (89,22),(81,25),(68,27),(52,29)],core)
    d.line([(65,27),(79,24),(86,21),(90,17),(91,14)],light,2)
    d.line([(84,7),(89,9),(92,12)],mid)
    # Fine broken shadows remain along the far rail, with staggered diagonal gaps.
    d.polygon([(9,0),(21,0),(30,5),(17,5)],CLEAR)
    d.polygon([(30,0),(42,0),(56,7),(48,7)],CLEAR)
    d.polygon([(54,0),(66,0),(76,9),(68,9)],CLEAR)
    d.polygon([(12,32),(23,27),(33,26),(24,32)],CLEAR)
    if phase in (2,3):
        d.polygon([(32,26),(53,22),(48,24)],mid)
        d.line([(14,28),(22,27)],edge)
        d.line([(42,3),(51,4)],edge)
    if phase >= 4:
        d.polygon([(0,0),(71,0),(82,11),(0,9)],CLEAR)
        d.polygon([(32,32),(51,24),(60,24),(46,32)],CLEAR)
        d.line([(52,3),(61,4),(66,5)],mid)
    if phase == 5:
        d.polygon([(0,0),(84,0),(90,13),(74,25),(0,32)],CLEAR)
        d.polygon([(0,25),(64,23),(61,32),(0,32)],CLEAR)
        d.line([(50,30),(60,28)],mid)
    return chip


def thrusts():
    page = Image.new("RGBA",(96*6,96))
    for i in range(6):
        for row in (KNIFE, RED):
            page.paste(thrust_pose(i,row),(96*i,32*row))
        page.paste(silver_thrust(i),(96*i,64))
    return page
