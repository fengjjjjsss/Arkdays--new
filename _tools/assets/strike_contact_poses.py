"""Short contact poses, drawn facing right on a 24 px working grid.

Each tuple is a hand-placed (left, top, pixel rows) ink layer. Dots leave
the lower layer intact. One working pixel occupies 2x2 atlas pixels. Colour
keys follow CombatFeedback.INK so the composite needs no extra palette.
"""
from PIL import Image, ImageColor, ImageDraw

INK = dict(zip("kmdsvbrfoayWhcigGlPBU", (
    ImageColor.getrgb("#" + h) + (255,) for h in (
        "231a29 533d54 957883 525e75 adc2d9 790f28 ca1126 ff3c3f ed6514 "
        "ffb439 ffec98 fffaf2 07516a 149eae 82e4ee 24594a 68c994 cfffe9 1d2a5c 416bd0 96b3df"
    ).split()
), strict=True))


def _atlas(*rows):
    page = Image.new("RGBA", (192, 48 * len(rows)))
    for j, poses in enumerate(rows):
        assert len(poses) == 4
        for i, layers in enumerate(poses):
            cell = Image.new("RGBA", (24, 24))
            if isinstance(layers, Image.Image):
                cell = layers
                layers = []
            for left, top, bitmap in layers:
                for y, line in enumerate(bitmap.split("/"), top):
                    for x, key in enumerate(line, left):
                        if key != ".":
                            assert 0 <= x < 24 and 0 <= y < 24, (j, i, x, y)
                            cell.putpixel((x, y), INK[key])
            assert cell.getbbox()
            page.paste(cell.resize((48, 48), Image.Resampling.NEAREST), (48*i, 48*j))
    return page


# Muzzle at (3,12). Hot wedge, swept fork, thin returning lip, lifted smoke.
RIFLE = [
    [(1, 7, "....ro/...oaayo/..oayyyyao/.oayyWWWWyyyao/ayWWWWWWWWWWyyyao/"
            "ayWWWWWWWWyyyao/.oayyWWyyyao/..oayyaaao/....ro")],
    [(2, 4, "..........roo/........oaaoo/......oaayo/.....oayy/....oayy.....ooo/..ooayyyyyaaaaaaaao/"
            ".oayWWWWyyyyyaao/ayWWWWyyyyaoo/ayyyaaoo..oo/.oaaaooo...ooo/...oor.ooooo/...r")],
    [(2, 9, "......bbrrr/....rfoo/..rfooooorrb/roorrb....bb/.rb")],
    [(4, 6, "....ssv/...sssss/....mmss/..ddmm/.smm/.sm")],
]

# The broad crown rolls back on both sides of a dark exhaust channel.
CANNON = [
    [(1, 4, "....mmmdm/...mbrrrbbm/..mbrrooorrbm/.mbrraaaaaoorbm/.broaaaaoooooorrb/brooooaaaaaoooorrb/"
            "roaaaaaaaooooorrbbb/roaaaaaaooooorrbb/rooooooooorrbbb/.brooooooorrrbm/..broooooorrbm/"
            "...mbbrrrbbmm/....mmmmmdm/......mmm"),
     (1, 5, "....roo/...oaaao/...ayyyyaa/..oayWWyyaao/.oayWWWWWyyyao/aayWWWWWWWWWyao/"
            "ayWWWWWWWWWWWya/ayWWWWWWWWWWWya/.ayWWWWWWWyyyao/.oayyWWyyyaao/..oayyyyaoo/"
            "....oaao/.....ro")],
    [(2, 1, ".....mmbbbbmm/...mmbrrrorrbm/..mbrrrooorrrbb/..brormmmbroorrbb/..brrmm..broooorrbm/"
            "...mm..bbrroooooorrb/....brroooooooorrrbbb/..bbroooooooorrrrbbb/..brooooooooorrrrbb/"
            ".broooooooorrbbbbb/broooorrbbb..mm/brrrbbrooooorrbb/...bbbroooooooorrbb/"
            "......brrmmboooorrbb/...mmbrrm..boooorrb/...mbrrrbbrroooorb/...mmmbrrroooorb/"
            ".....mmmbbrrbmm/......mmmdmm"),
     (2, 2, "......ooo/....oaaaaoo/...oaayyaaaao/...oay..oyyyao/....o...oaayyyyo/.....oaaayyyyyyaoo/"
            "...oaayyyyyyyaaaaoo/..aayyWWWWyyyyyyaa/.ayWWWWWWWWWyyyao/ayyWWWWyyyyyaaao/"
            "ayyyyaaaaoo...ro/.oaaaaoyyyyaao/..oor.oaayyyyyyao/......oaa..oyyyao/....oooa...oayaa/"
            "....roaaooaayao/......oaaaaoo/........oo")],
    [(3, 2, "........ddss/......ddmmssooo/.....dmmmkooaaao/.....mmkk.oaa.oo/.......b..oo...o/"
            "....brrroooo/.brrfooooobb/rfooorrbbkk/orrb..kkmmmsss/..kmkkmmsdddd/"
            "...mss...mmmkbb/.........brrooo/.......brr..oaao/......brr...ooo/.......rooooo/"
            "........brrb")],
    [(6, 1, "......sssss/....ssvvsssm/...ssssmmmms/...msm...mm/....mm/..ssm/.ssmm...mm/"
            "mm....mmsd/.....mssd/.....ms/......mm/.......mms/.........sss")],
]

# A single dent (3,12) ejects one tangential shaving and two shorter ones.
RICOCHET = [
    [(0, 6, "......o/....oa/..msay/.svWya/svWWWyao/svWWWya/.svyyao/..sooa/...b.o"),
     (8, 7, ".oo/oa")],
    [(0, 1, "...............ao/............oaayo/..........oayyy/.........oayyyo/........ayyy/"
            ".......ayyo/.....oayyo/....oayo....oaaao/...oayo..oaayyo/..vya..ooao/.syao/"
            ".maao/....oaa/.....oyaao/.......roo")],
    [(8, 0, "..........oaaao/.........aayyo/.......oaayo/......oao/.....oo"),
     (13, 5, "....oaa/..oayo/.oo"), (10, 15, "roo/.oaaa/..roao")],
    [(18, 0, "..oo/.oo"), (17, 17, "oo/.ro")],
]

# Shield contact at (12,12). Dark inner bevel, turquoise face and a bright
# outside lip. Only the compressed sector flattens before it springs back.
DENT = [(6, 1, "hhcc/.hchci/.hhcci/..hhcci/...hhcci/..hhccci/...hcccii/..hhcciii/"
         ".hhcciiWi/.hcciiWWi/hhcciWWWi/.hcciiWWi/..hcciiWi/..hhcciii/...hhccci/"
         "..hhccci/..hhcci/.hhccci/.hhcci/hccci/hhc")]
BLOCK = [
    DENT,
    [(6, 1, "hhc/.hcci/.hhcci/..hhcci/...hhcci/....hccci/...hhcccii/....hcccii/"
            "...hhcciii/...hccciii/..hhccciWi/...hccciii/...hhcciii/....hcccii/"
            "...hhccci/...hhccci/..hhccci/..hccci/.hhcci/hhcci/hcc")],
    [(7, 2, "hc/hcci/.hcci/..hcci/..hhcci/...hhcci/...hhccci/....hccci/"
            "....hcccii/...hhcccii/....hcccii/....hccci/...hhccci/...hhcci/..hhcci/"
            "..hcci/.hcci/hcci/hc")],
    [(9, 4, "hc/.hc/.hci/..hci/..hcci/...hcci/...hcci/...hcci/...hcci/..hhcci/"
            "..hcci/..hci/.hci/.hc/hc")],
]
SHIELD = [
    DENT,
    [(6, 1, "hhcc/.hchci/.hhcci/..hhcci/...hhcci/..hhccci/...hcccii/..hhccii/"
            ".hhcci..ii/.hci..iWii/hi..iWWcii/..iWiihci/.iihh..cii/..h..cii.i/"
            "....iccci/..hhccci/..hhcci/.hhccci/.hhcci/hccci/hhc")],
    [(4, 0, "hhcc/.hcci/.hhcci/..hhcci/..hhccii/.hhccii/.hcii/hi"),
     (14, 7, ".....i/...iii/.iWiic/iWiccc/.icchh/..cch/....h"),
     (7, 13, "....i/...ici/..iicci/.ihccci/hhhccci/.hccci/.hcci/hcci/hcc")],
    [(1, 0, ".hc/.hcci/hcii/hi"), (11, 15, "i/iic/.icci/.hccci/.hhcci/..hcci/..hci/..hc")],
]

# Two large blue prisms and a short basal shard close onto the hand.
CAST = [
    [(3, 1, "....BBP/...BBPP/..UBBPP/.PUBBP/.PUBBP/UPBBP/UPBBP/UUBP/UBP/UP"),
     (9, 7, ".......BBBBP/.....BBPPPP/..UUPPPPPP/.UUUBBBBBP/WWUBBBBBP/UBBBBBBP/BBBBP"),
     (3, 13, "UBB/UPBB/UUPBB/.UPBP/.UBP/..P")],
    [(2, 3, "....BBP/...BUPP/..BUUP/.PUUBP/.PUBBP/UUBBP/UUBP/UBP"),
     (6, 8, ".......BBBP/....BBBPPP/..UUPPPPP/.WUUBBBBP/WWUBBBBP/UBBBBBP/BBBP"),
     (2, 13, "UBB/UUPBB/.UPBB/.UBBP/..PP")],
    [(1, 6, "...BBP/..PUBP/.PUBBP..BBP/.UUBP.BBPP/UUWBBPPPP/UWWWUUBBP/BUWWUBBP/"
            "BBUUBBP/.BPBBP/..UPP/...P")],
    [(1, 9, "...BBP/.PUBP/UUUBP/UBBP/BP")],
]


def pulses():
    return _atlas(RIFLE, CANNON, RICOCHET, SHIELD, BLOCK, CAST)


# Short blade sweeps down the leading side. Only the travelling lip is white.
STEEL = [
    [(6, 2, "ssvvv/..msvWWv/....msvWWv/......ssvWW/........svW/.........sv")],
    [(5, 2, "sssvv/..mmssvv/.....msvWv/.......msvWv/........msvWW/.........ssvWW/"
            "..........msvWW/.........mmsvWWv/...........msvWW/..........mssvWWW/"
            "..........msvvWWv/...........svWWv/............vWv/............vv")],
    [(14, 6, "s/.ss/..sv/..msv/..msvv/...msvv/....svW/..msvWWv/..msvWWv/.msvWWW/"
             "..svWWv/.svWWv/svWWv/vWv/v")],
    [(11, 14, ".......ss/......svv/.....msvv/....msvv/...msvv/..svv/ssv")],
]

# The source lies on +X. A heavy cut sheds a reverse bevel to the left.
CUT = [
    [(5, 4, ".............r/............fr/...........ff/.........rfyb/........rfyWb/"
            "......rrfyWr/......fyWWfb/....rfyWWfb/....fyWWrb/...fyWfb/..ryWb/.rfyb/.ff/r")],
    [(3, 3, "................r/..............rf/.............rfb/............rfb/"
            "..........rrffb/..........fffb/........rfffrb/.......rffyfb/......brfyfb/"
            ".....brfffrb/.....rfffb/....rffb/...rfbb/..rfb/.rfb/rb")],
    [(4, 5, ".............b/............rb/...........rb/.........brrb/.........rrb/"
            "........rrb/......brrrb/.....brrrb/.....rrb/....rrb/...rbb/..rb/.b/b")],
    [(7, 7, ".........b/.......bb/......bb//....bbb/...bbb/..bb/.b/b")],
]
HEAVY = [
    CUT[0],
    CUT[1] + [(2, 5, "brro/.rfooaa/..bfyyaaa/.....rfyya/.......rr")],
    CUT[2] + [(0, 3, "rrrb/.rfffr/..bffrrr/....brrb"), (3, 10, "rrr/..br")],
    CUT[3] + [(0, 3, "rb/.rrb/..bb")],
]

# Offset upward trails wrap the torso. Cool white tips stay below the face.
LEAVES = [
    [(2, 14, ".ll/lWWl/GlGGG/gGlGGGG/.ggGGgggg/....ggg"),
     (13, 16, "......lW/....lWWl/..GGlGGg/GGGGggg/gggg"), (8, 21, "ggGGG")],
    [(1, 9, "lW/lWl/GllG/gGlGG/.gGlG/.ggGGG/..gggGGG/....gggggg"),
     (14, 12, ".......W/......ll/.....lWG/...GllGg/..GlGGg/GGGggg/ggg"),
     (3, 17, "GG/.gGGG/....ggg"), (15, 20, "....G/ggGG")],
    [(1, 5, "...lW/..lWl/.lWGg/GlGG/GGG/gGG/.gG/..gGG/...gg"),
     (16, 8, ".lW/.lWl/..GlG/...GG/.GGgg/GGgg/gg"), (4, 15, "GG/.gGGG/....gg")],
    [(4, 4, "...llG/..lGG/.GGg/Gg"), (14, 6, "lG/.lGG/..gGG/....g"), (18, 11, ".G/Gg")],
]

# Support exhaust rises in world space. Keep the base over the breech.
SMOKE = [
    [(9, 10, ".sss/ssmm/.mm")],
    [(7, 7, "..sss/.svvss/sssssmm/.mmmsssm/...mssmm/....mm")],
    [(5, 3, "...ssss/.ssvvvss/ssvvssssm/ssssmmmsm/.mmm..sssm/.....sssm/"
            "....ssmm/...ssm/...mm")],
    [(3, 1, "..sss/.svvsss/sssssmm/.mmm/......sss/.....ssmm/....sm")],
]

# Upper jaw leads, lower fangs close in the gaps. No mirrored teeth.
BITE = [
    [(3, 2, "rrfffff/..fyyyyyfff/....ryyyryyyfff/.....ryr..ryyyyff/......r....ryr.rr/............r"),
     (5, 15, ".....r.......r/....ryr.....ryr/...ryyr..rrryyf/rrryyyyfyyffr/fffffrrr")],
    [(3, 5, "rfffffff/..ryyyyyyfff/....ryyyyryyyfff/.....ryyr..ryyyyyff/......ryr...ryyr..r/"
            ".......r.....ryr/..............r"),
     (6, 14, ".....r......r/....ryr....ryr/...ryyr..rryyf/rrfyyyyyyfff/ffffrr")],
    [(5, 8, "rfffff/..ryyyyffff/....ryyryyyyyff/.....ryr.ryyr..f/....rrfyyrrryyf/"
            "..rfyyyyyyyyff/fffr...rr")],
    [(7, 9, "rrr/..rffrr/......rr...rf/........rff/.....rrr")],
]

# Blunt compression in the centre, two low dust feet peeling away.
CONTACT = [
    [(5, 7, ".....dd/.....daa/...ddaay/..ddaayy/.ddaayyy/mddaayyy/.mmdaayy/....mdaa/.....mm")],
    [(4, 4, ".....dd/....daadd/......daam/.......day/......mday/...mdddaay/..ddaayyya/"
            ".dyaaaayya/mdddaayyya/.mmdmddaay/.....mdday/......mdd/....dddam/..ddaam/..mmm")],
    [(4, 1, "..ddd/.dyaddd/mmddaadm/...mmdddm/......mmmd/.........m"),
     (12, 9, ".md/dm/dm/.m"), (3, 15, ".........dm/......dddam/...dddaadm/.ddaaddmm/mmmddmm")],
    [(2, 0, ".dddm/mmddm/....mm"), (11, 4, "dd/.m"), (2, 19, "...ddd/.ddmm/mm")],
]


def _bayonet_tip():
    """Original dedicated bayonet glints. Keep these four cels pixel-identical."""
    glint = [
        [(0,11),(4,11),(5,9),(5,12),(2,13)],
        [(0,12),(6,9),(8,4),(10,9),(21,10),(8,13),(5,18),(4,13)],
        [(0,12),(9,9),(19,10),(12,11),(8,14),(3,13)],
        [(7,13),(13,11),(18,12),(14,12),(9,14)]
    ]
    frames = []
    for i, points in enumerate(glint):
        point = Image.new("RGBA", (24, 24))
        ink = ImageDraw.Draw(point)
        ink.polygon(points, "#09070d", "#433248")
        ink.line(points[:2], "#765780")
        if i in (1, 2):
            ink.line([(5,11),(12,10)], "#b095bd")
        frames.append(point)
    return frames


def impacts():
    return _atlas(STEEL, CUT, LEAVES, SMOKE, BITE, CONTACT, _bayonet_tip(), HEAVY)
