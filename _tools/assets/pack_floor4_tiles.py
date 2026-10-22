"""Build 16px Lungmen industrial tiles; deterministic, palette-locked pixel art."""
from pathlib import Path
import json
import shutil
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'resources/texture/floor4'
PREVIEW = ROOT.parent / '_artifacts/floor4'
# Locked mixed-material street palette; cool neon is an accent, not every floor.
PALETTE = ['#141c2a','#202c3e','#2d3c52','#3b4e66','#526981','#70869b',
           '#969f9e','#b6a66c','#d2b95c','#836f3b','#244856','#367884',
           '#56b9c7','#8be0da','#553648','#9a4057','#d15a66','#ef9290',
           '#353444','#544b6a','#8874a0',
           '#353b40','#4a555b','#63717a','#84939b','#a5b3b5',
           '#383642','#55505e','#756a78','#96909c',
           '#252b30','#414b52','#62766c']
NAMES = ['concrete_plain','slate_paving','asphalt_cracked','hazard_plate','drain',
         'cable_floor','equipment_block','recessed_shaft','wall_n','wall_s',
         'wall_w','wall_e','wall_nw','wall_ne','wall_sw','wall_se']
DYNAMIC = ['red_spawn_gate','cyan_signal','vent_fan','electric_conduit']


def material_palette(kind):
    """Keep shared signal colors while varying the surface and bevel colors."""
    p = PALETTE[:]
    indices = {
        'concrete': [21,21,22,23,24,25],
        'brick': [21,26,27,28,29,25],
        'asphalt': [30,30,21,31,22,24],
        'olive': [21,21,22,32,24,25],
        'bronze': [30,26,27,22,28,29],
    }.get(kind)
    if indices:
        for slot,index in enumerate(indices): p[slot] = PALETTE[index]
    return p


def canvas(kind='concrete'):
    p = material_palette(kind)
    im = Image.new('RGB',(16,16),p[3])
    d = ImageDraw.Draw(im)
    d.line((0,0,15,0),fill=p[4])
    d.line((15,0,15,15),fill=p[4])
    d.line((0,15,15,15),fill=p[2])
    d.line((0,1,0,15),fill=p[2])
    return im,d


def static_tile(i):
    kind = {1:'brick',2:'asphalt',3:'olive',4:'bronze'}.get(i,'concrete')
    im,d = canvas(kind)
    if i==1:
        d.line((1,7,14,7),fill=PALETTE[27])
        d.line((7,1,7,6),fill=PALETTE[27])
        d.line((3,8,3,14),fill=PALETTE[27])
        d.line((11,8,11,14),fill=PALETTE[27])
        d.line((2,2,5,2),fill=PALETTE[29])
        d.line((5,10,8,10),fill=PALETTE[29])
    elif i==2:
        d.line([(9,1),(8,4),(10,6),(8,8),(7,12),(4,13)],fill=PALETTE[30])
        d.line([(10,2),(9,4),(11,6)],fill=PALETTE[22])
        for point in [(3,3),(12,10),(4,11),(11,3)]: d.point(point,fill=PALETTE[22])
    elif i==3:
        d.rectangle((1,1,14,14),outline=PALETTE[1],width=2)
        for n in range(2,14):
            c=PALETTE[8] if (n//3)%2 else PALETTE[2]
            d.point((n,1),fill=c); d.point((n,14),fill=c)
            d.point((1,n),fill=c); d.point((14,n),fill=c)
        d.rectangle((3,3,12,12),outline=PALETTE[4])
    elif i==4:
        d.rectangle((3,3,12,12),fill=PALETTE[1],outline=PALETTE[5])
        for x in range(5,12,2): d.line((x,5,x,10),fill=PALETTE[3])
    elif i==5:
        d.rectangle((0,6,15,9),fill=PALETTE[1])
        d.line((0,7,15,7),fill=PALETTE[10])
        for x in (2,8,13): d.line((x,7,x+1,7),fill=PALETTE[12])
        d.line((0,9,15,9),fill=PALETTE[4])
    elif i==6:
        d.rectangle((1,1,14,14),fill=PALETTE[1])
        d.rectangle((2,1,13,11),fill=PALETTE[4],outline=PALETTE[5])
        d.rectangle((4,3,11,8),fill=PALETTE[3])
        d.line((3,12,12,12),fill=PALETTE[8])
    elif i==7:
        d.rectangle((2,2,13,13),fill=PALETTE[0],outline=PALETTE[5])
        d.line((3,3,12,3),fill=PALETTE[1],width=2)
        d.line((12,4,12,12),fill=PALETTE[2])
    elif i>=8:
        # Raised concrete, a dark front face and a foot shadow read as solid walls.
        # The full 16px tile stays opaque and collidable; no floor-like flat trim.
        im=Image.new('RGB',(16,16),PALETTE[0]); d=ImageDraw.Draw(im)
        edges={8:'n',9:'s',10:'w',11:'e',12:'nw',13:'ne',14:'sw',15:'se'}[i]
        d.rectangle((0,0,15,4),fill=PALETTE[24])
        d.line((0,0,15,0),fill=PALETTE[25])
        d.line((0,4,15,4),fill=PALETTE[21])
        d.rectangle((0,5,15,12),fill=PALETTE[22])
        d.rectangle((2,5,13,10),fill=PALETTE[23])
        d.line((2,5,13,5),fill=PALETTE[24])
        d.line((2,10,13,10),fill=PALETTE[21])
        # Sparse yellow/black safety tabs on the raised face, never across floors.
        for x in range(2,14):
            d.point((x,12),fill=PALETTE[8] if (x//3)%2 else PALETTE[1])
        d.line((1,13,14,13),fill=PALETTE[9])
        if 'w' in edges:
            d.line((0,1,0,12),fill=PALETTE[25])
            d.line((1,5,1,12),fill=PALETTE[21])
        if 'e' in edges:
            d.line((15,1,15,12),fill=PALETTE[21])
        d.point((4,7),fill=PALETTE[25]); d.point((11,7),fill=PALETTE[21])
    return im


def dynamic_tile(kind,frame):
    im,d=canvas()
    if kind==0:
        d.rectangle((2,2,13,13),fill=PALETTE[0],outline=PALETTE[15])
        d.line((3,3,12,3),fill=PALETTE[16+(frame==1)])
        d.line((3,12,12,12),fill=PALETTE[16])
        d.line((3,4,3,11),fill=PALETTE[16]); d.line((12,4,12,11),fill=PALETTE[16])
        for y in (5,8):
            x=5+frame%3
            d.line([(x,y),(x+2,y+1),(x,y+2)],fill=PALETTE[17])
    elif kind==1:
        d.rectangle((2,2,13,13),fill=PALETTE[10],outline=PALETTE[12])
        d.line([(5,10),(8,4),(11,10),(5,10)],fill=PALETTE[13 if frame%2 else 12])
        d.line((3+frame*3,14,4+frame*3,14),fill=PALETTE[13])
    elif kind==2:
        d.rectangle((2,2,13,13),fill=PALETTE[1],outline=PALETTE[5])
        blades=[[(7,7),(5,3),(9,3),(9,6)],[(8,7),(12,5),(12,9),(9,9)],
                [(8,8),(10,12),(6,12),(6,9)],[(7,8),(3,10),(3,6),(6,6)]]
        for j,b in enumerate(blades): d.polygon(b,fill=PALETTE[4+(j==frame)])
        d.rectangle((7,7,8,8),fill=PALETTE[6])
    else:
        d.rectangle((0,5,15,10),fill=PALETTE[1])
        d.line((0,6,15,6),fill=PALETTE[19]); d.line((0,9,15,9),fill=PALETTE[10])
        x=frame*4
        d.line([(x,8),(x+1,7),(x+2,8),(x+3,7)],fill=PALETTE[13])
    return im


def resource():
    s=['[gd_resource type="TileSet" format=3]',
       '[ext_resource type="Texture2D" path="res://resources/texture/floor4/lungmen_static.png" id="1"]',
       '[ext_resource type="Texture2D" path="res://resources/texture/floor4/lungmen_dynamic.png" id="2"]',
       '[sub_resource type="NavigationPolygon" id="Nav"]',
       'vertices = PackedVector2Array(-8, -8, 8, -8, 8, 8, -8, 8)',
       'polygons = Array[PackedInt32Array]([PackedInt32Array(0, 1, 2, 3)])','agent_radius = 0.0',
       '[sub_resource type="TileSetAtlasSource" id="Static"]','texture = ExtResource("1")',
       'texture_region_size = Vector2i(16, 16)']
    for i,name in enumerate(NAMES):
        p=f'{i%4}:{i//4}/0'; s += [f'{p} = 0',f'{p}/custom_data_0 = "{name}"']
        if i<6: s += [f'{p}/navigation_layer_0/polygon = SubResource("Nav")']
        else: s += [f'{p}/physics_layer_0/polygon_0/points = PackedVector2Array(-8, -8, 8, -8, 8, 8, -8, 8)']
    s += ['[sub_resource type="TileSetAtlasSource" id="Dynamic"]','texture = ExtResource("2")','texture_region_size = Vector2i(16, 16)']
    for i,name in enumerate(DYNAMIC):
        p=f'0:{i}'; s += [f'{p}/animation_columns = 4',f'{p}/animation_speed = 6.0']
        s += [f'{p}/animation_frame_{f}/duration = 1.0' for f in range(4)]
        s += [f'{p}/0 = 0',f'{p}/0/custom_data_0 = "{name}"']
    s += ['[resource]','tile_size = Vector2i(16, 16)','physics_layer_0/collision_layer = 1',
          'navigation_layer_0/layers = 1','custom_data_layer_0/name = "purpose"',
          'custom_data_layer_0/type = 4','sources/0 = SubResource("Static")','sources/1 = SubResource("Dynamic")']
    (ROOT/'resources/floor4_tileset.tres').write_text('\n\n'.join(s)+'\n',encoding='utf-8')


def main():
    OUT.mkdir(parents=True,exist_ok=True); PREVIEW.mkdir(parents=True,exist_ok=True)
    atlas=Image.new('RGB',(64,64))
    for i in range(16): atlas.paste(static_tile(i),(i%4*16,i//4*16))
    atlas.save(OUT/'lungmen_static.png')
    anim=Image.new('RGB',(64,64))
    for kind in range(4):
        for frame in range(4): anim.paste(dynamic_tile(kind,frame),(frame*16,kind*16))
    anim.save(OUT/'lungmen_dynamic.png'); resource()
    allowed={tuple(bytes.fromhex(c[1:])) for c in PALETTE}
    for im in (atlas,anim): assert set(im.get_flattened_data())<=allowed
    preview=Image.new('RGB',(144,80),'#101827')
    preview.paste(atlas,(0,16)); preview.paste(anim,(80,16))
    preview.resize((1152,640),Image.Resampling.NEAREST).save(PREVIEW/'tiles_overview.png')
    # A repeat/join preview checks quiet floors and the connected wall perimeter.
    room=Image.new('RGB',(16*16,16*12))
    for y in range(12):
        for x in range(16):
            k=0
            if y==0: k=12 if x==0 else 13 if x==15 else 8
            elif y==11: k=14 if x==0 else 15 if x==15 else 9
            elif x==0: k=10
            elif x==15: k=11
            elif (x,y) in [(5,4),(6,4),(5,5),(6,5),(10,7)]: k=6
            elif x in (2,13): k=3
            elif y==8: k=5
            elif x in (4,11): k=1
            elif 7<=x<=8: k=2
            elif (x*7+y*11)%23==0: k=2
            room.paste(static_tile(k),(x*16,y*16))
    room.paste(dynamic_tile(0,0),(2*16,4*16)); room.paste(dynamic_tile(1,0),(13*16,4*16))
    room.resize((1024,768),Image.Resampling.NEAREST).save(PREVIEW/'tiles_room_preview.png')
    gif=[]
    for f in range(4):
        strip=Image.new('RGB',(64,16))
        for k in range(4): strip.paste(dynamic_tile(k,f),(k*16,0))
        gif.append(strip.resize((768,192),Image.Resampling.NEAREST))
    gif[0].save(PREVIEW/'tiles_animation.gif',save_all=True,append_images=gif[1:],duration=167,loop=0)
    src=ROOT/'art_source/references/floor4/tiles'; src.mkdir(parents=True,exist_ok=True)
    attachments=Path('C:/Users/27079/.codex/codex-remote-attachments/01a11fbb-3134-7e83-93ea-6fa6026184be/6590C338-B00F-485C-976C-DBAE7794A410')
    for i in (9,10):
        dest=src/f'lungmen_reference_{i}.jpg'
        if not dest.exists(): shutil.copyfile(attachments/f'{i}-照片-{i}.jpg',dest)
    (src/'palette.json').write_text(json.dumps(PALETTE,indent=2)+'\n',encoding='utf-8')
    print('16 static tiles + 4 distinct four-frame animations; 16px; palette verified')


if __name__=='__main__': main()
