"""Paint the three pickup effects, including the one-pixel field limits.

Each strip is a local drawing on a curved ground plane. Coordinates run
along the rim in pixels, then inward. Nothing is scattered or rotated at
run time. Rows are the travelling front, heavy skid marks and cut panes.
"""
from math import cos, sin, radians, hypot

from PIL import Image, ImageDraw


def brush(draw, angle, width=1, depth=1, lift=0):
    def point(x, y):
        a = radians(angle) + x * width / 80
        r = 78 - lift - y * depth
        return round(79.5 + r * cos(a)), round(79.5 + r * sin(a))

    def paint(color, *pts):
        draw.polygon([point(x, y) for x, y in pts], fill="#" + color)
    return paint


# Skewed split slab, blunt skid, little chip and a low broken shelf.
def skid(p, style, glint):
    lip = "bce3ffd8" if glint else "8ebeeeb4"
    if style == 0:
        p("29457268", (-25,1), (19,0), (12,8), (6,8), (5,15), (-13,25), (-8,17), (-19,18))
        p("152b499d", (-23,2), (15,0), (7,6), (5,11), (-12,23), (-12,17), (-4,11), (-16,13))
        p("325689da", (-22,1), (17,0), (5,6), (4,10), (-10,20), (-7,14), (-1,9), (-17,11))
        p("518edbdd", (-20,2), (9,0), (0,5), (-3,10), (-10,16), (-7,8), (-16,9))
        p("87bffbc6", (-20,2), (-4,1), (-12,4), (-15,7), (-15,4))
        p(lip, (-8,5), (6,1), (-1,4), (-4,8), (-6,8))
        p("7bb8edd3", (11,6), (18,3), (8,13), (8,10), (4,12))
        p("25426697", (6,14), (1,20), (3,15))
        p("89b3d794", (-13,21), (-16,26), (-21,27), (-19,24))
        p("2443678c", (-24,15), (-17,11), (-24,18))
        p("9ac2e6a8", (-24,14), (-18,12), (-24,16))
        p("548dc6ac", (-3,22), (3,18), (-7,27))
    elif style == 1:
        p("122342af", (-10,0), (14,0), (11,4), (6,5), (4,16), (0,14), (-2,9), (-5,9))
        p("426a9de0", (-10,0), (12,0), (10,3), (4,4), (3,14), (-1,8), (-5,7))
        p("6298d6c4", (-10,0), (6,0), (1,3), (2,11), (-2,6), (-5,6))
        p(lip, (-9,0), (4,0), (0,2), (-5,3))
        p("6e9ad2aa", (-11,4), (-8,6), (-6,12), (-9,10))
    elif style == 2:
        p("1e365cb3", (-8,0), (9,0), (5,4), (5,7), (1,10), (-2,6))
        p("527aabd4", (-8,0), (8,0), (4,3), (3,7), (-1,5))
        p(lip, (-6,0), (5,0), (3,2), (-3,2))
    else:
        p("30598778", (-26,0), (18,1), (16,9), (23,17), (5,12), (-8,14), (-11,6))
        p("172f4eae", (-18,2), (9,0), (17,10), (12,9), (18,20), (1,12), (-9,11))
        p("426ea4e0", (-19,1), (10,0), (15,8), (8,6), (15,17), (2,10), (-7,9))
        p("69a1ded0", (-18,1), (5,1), (9,5), (-2,4), (9,13), (-4,8))
        p(lip, (-15,1), (0,1), (-5,3), (-1,7), (-9,3))
        p("80b8eac3", (11,1), (16,1), (22,9), (16,6))
        p("3b669aa6", (-17,7), (-11,8), (-2,20), (-8,15), (-12,15))
        p("90c6ee91", (-15,9), (-11,10), (-8,14))
        p("22416f9f", (5,16), (12,20), (13,22), (6,20))
        p("87b7e9b8", (6,16), (12,20), (8,19))
        p("9dbfe8a1", (18,18), (22,20), (24,23), (20,22))


def slow(draw, f):
    # Three groups catch and let go at different times.
    drag = [
        (.28,.76,1.14,1,1,1,.98,.98,1,.74,.42,.18),
        (.24,.46,.87,1.1,1,1,1,.98,.98,1,.76,.35),
        (.45,1.04,1,1,.96,.96,1,1,1,.52,.30,.12),
    ]
    for angle, style, width, group in (
        (7,1,1,1), (19,2,.55,1), (55,0,1.22,0), (84,2,.65,2),
        (101,1,.9,2), (139,3,1.1,1), (176,2,.86,0),
        (205,0,-.9,0), (222,2,.56,0), (267,3,-.79,2),
        (302,1,-.7,1), (343,2,.77,2),
    ):
        skid(brush(draw, angle, width, drag[group][f]), style, f in (1, 3 + group * 2))
    for angle, span, depth in ((32,1.4,0), (114,1,1), (160,.61,1), (240,.84,2), (319,1.18,0)):
        p = brush(draw, angle, span, drag[depth][f])
        p("578bd056", (-11,0), (18,1), (7,6), (5,4), (-14,9), (-4,4))
        p("96bdeb85", (-10,1), (4,1), (-1,3), (-12,5))
        p("386ca084", (8,6), (14,4), (3,11))
    if f < 3:
        for angle, length in ((58,17), (145,9), (202,13), (277,12)):
            p = brush(draw, angle, lift=(5,12,19)[f])
            p(("78a7d7aa","90b7dead","50719868")[f], (-length,0), (2,0), (5,2), (-6,2))


def silence(draw, f):
    # Paired sheared planes. Hard stops at the ends and a dark channel
    # between the cuts. Stagger their high edges as suppression releases.
    for angle, width, group in (
        (354,-.89,2), (29,.49,0), (72,1.15,1), (121,.68,2),
        (157,1.1,0), (186,.48,1), (232,-.85,2), (292,.92,0), (310,.47,1),
    ):
        inset = (0, 2, 3)[f] if f < 3 else 3
        p = brush(draw, angle, width, lift=inset)
        dim = f >= 9 + group
        bright = "65d6c88a" if dim else "cbfff4e8"
        if angle in (354, 72, 232):
            p("347c8274", (-25,0), (-10,2), (0,2), (14,0), (5,7), (1,7), (-9,14), (-7,8), (-19,9))
            p("66ead09c", (-24,0), (-13,1), (-3,1), (-12,7), (-19,6))
            p("66bda9ba", (0,1), (19,0), (7,5), (-4,6))
            p("193e4aa9", (-19,5), (-4,5), (-8,8), (-22,7))
            p(bright, (-25,0), (-9,1), (-14,3), (-21,2))
            p(bright, (-1,1), (19,0), (5,2), (-4,3))
            p("65e1c6a6", (-20,8), (0,7), (-10,13), (-8,10), (-17,10))
            p(bright, (-20,8), (1,7), (-5,9), (-18,9))
            p(bright, (6,7), (13,6), (9,8), (4,8))
            p("7aded3ae", (16,5), (25,1), (21,5))
        elif angle in (157, 292):
            p("37918b7b", (-23,2), (4,0), (2,3), (21,2), (14,9), (8,8), (3,12), (-5,8))
            p("72e7d597", (-22,2), (0,1), (-6,6), (-13,6))
            p("27525a9b", (-12,5), (2,4), (0,7), (-6,7))
            p(bright, (-22,2), (0,0), (-6,2), (-17,3))
            p(bright, (5,2), (20,2), (12,4), (2,3))
            p("57a99ea8", (-6,8), (17,6), (9,11), (3,11))
            p(bright, (-7,8), (17,6), (10,8), (-3,9))
            p(bright, (-15,8), (-10,8), (-13,9), (-17,9))
        else:
            p("163d4c9c", (-16,1), (11,1), (8,5), (-17,5))
            p("50ccaec2", (-15,0), (13,0), (10,2), (-16,2))
            p(bright, (-14,0), (13,0), (9,1), (-13,1))
            p("478789a8", (-10,6), (16,6), (14,8), (-13,8))
            p(bright, (-10,6), (15,6), (12,7), (-11,7))
            p(bright, (16,0), (20,0), (17,2), (14,2))
        if f in (1, 2, group * 2 + 3, group * 2 + 4):
            if f % 2:
                p("98ffea9c", (-8,12), (2,12), (0,13), (-10,13))
                p("efffffdc", (5,12), (8,12), (6,13), (4,13))
            else:
                p("98ffea9c", (-5,13), (0,13), (-2,14), (-7,14))
                p("affae8aa", (6,13), (8,13), (7,14), (5,14))
    if f < 4:
        x = (47, 25, 9, 2)[f]
        for sign in (-1, 1):
            def pane(u, v):
                return 80 + sign * (x + u), 80 + sign * v
            draw.polygon([pane(0,-25), pane(4,-19), pane(2,16), pane(0,22)], "#61ddc49c")
            draw.line([pane(0,-24), pane(0,12)], "#d6fff4d8", 2)


# The pressure front folds over at the bottom and tears open at the
# flanks. Each tuple sets the left and right reach and trailing depth.
def wave(draw, f):
    left, right, tail = [
        (1,1,.45), (1,1,.82), (.95,1,1), (.85,1,1.18),
        (.93,.86,1), (.82,.8,.82), (.74,.8,.62), (.72,.62,.46),
        (.64,.51,.32), (.45,.35,.21), (.25,.28,.15), (.15,.15,.1),
    ][f]
    # Uneven tongues with a chipped back and a narrow white leading face.
    for angle, span, height in (
        (6,1.15,1.14), (37,.56,.8), (74,1.47,1.42), (113,1.05,1.28),
        (151,1.17,1.35), (186,.64,.66), (215,1.18,.65), (263,1.35,.43),
        (305,.72,.57), (338,.74,.48),
    ):
        if f >= 9 and height < .85:
            continue
        p = brush(draw, angle, span * (left if angle > 90 and angle < 270 else right), tail * height)
        if f < 10 and angle == 113:
            p("2179aebd", (-25,2), (-3,0), (17,1), (7,6), (15,9), (-1,8), (-8,11), (-5,6))
            p("25c8fbe7", (-23,2), (-3,0), (18,1), (2,4), (8,7), (-6,5))
            p("e5fffffc", (-19,1), (16,0), (4,2), (-3,2), (-6,4))
        elif f < 10 and angle in (263, 338, 186):
            p("1799d7c8", (-25,1), (-12,0), (24,0), (13,5), (2,5), (-7,8), (-4,4))
            p("b1fffffa", (-23,1), (-11,0), (21,0), (10,2), (4,2), (0,4), (-8,2))
        elif f < 10 and angle in (6, 215, 37):
            p("226dacc4", (-20,0), (22,0), (4,4), (13,8), (4,7), (0,12), (-5,6))
            p("41daffef", (-21,0), (24,0), (0,3), (9,6), (-4,5))
            p("edfffffb", (-11,0), (22,0), (3,2), (-4,2), (-1,4))
        elif f < 10:
            p("2068afae", (-27,1), (-15,0), (17,0), (24,2), (3,5), (0,9), (-2,7),
              (-13,15), (-10,8), (-19,9), (-12,5))
            p("25c8fbea", (-27,1), (-17,0), (19,0), (10,3), (-3,5),
              (-11,11), (-8,5), (-19,6), (-13,3))
            p("e5fffffc", (-22,1), (-15,0), (19,0), (4,2), (-8,3), (-12,5), (-11,2))
        if 1 <= f <= 5 and angle in (74, 151, 215, 305):
            p("83eefff0", (-19,12), (-12,9), (-15,13), (-23,16))
            p("38b5eebe", (10,6), (17,5), (13,7), (1,10))
    # Separate, slow wake remains inside the spent wave, with no second ring.
    if f >= 3:
        for angle, span in ((32,.64), (69,1.3), (141,1.15), (211,.6), (289,.95)):
            w = (1,1,.92,.88,.8,.74,.67,.55,.34)[f-3]
            p = brush(draw, angle, span * w, lift=(21,20,19,17,15,13,12,12,12)[f-3])
            p("7ddafdb0", (-18,2), (2,0), (16,0), (5,2), (-4,2), (-9,4))
            p("cbffffcd", (-6,1), (8,0), (1,1), (-8,2))


def field_limit(row):
    tile = Image.new("RGBA", (160, 160))
    if row:
        hue = (131,176,221) if row == 1 else (138,227,210)
        for y in range(160):
            for x in range(160):
                u, v = abs(x - 79.5), abs(y - 79.5)
                r = hypot(u, v)
                if 73 < r <= 80:
                    border = hypot(max(u,v) + 1, min(u,v)) > 80
                    tile.putpixel((x,y), (*hue, 109 if border else 10 if r > 76 else 5))
    return tile


def fields():
    page = Image.new("RGBA", (1920, 480))
    for row, painter in enumerate((wave, slow, silence)):
        base = field_limit(row)
        for frame in range(12):
            tile = base.copy()
            painter(ImageDraw.Draw(tile), frame)
            page.paste(tile, (160 * frame, 160 * row))
    return page
