"""Fetch attributed Arknights visual references and pack production atlases."""
from pathlib import Path
import json
import urllib.request
import shutil
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
REFERENCES = ROOT / "art_source/references/floor2"
SOURCES = ROOT / "art_source/sources"
ENEMIES = {
    "hound": "enemy_1000_gopro", "soldier": "enemy_1002_nsabr",
    "scavenger": "enemy_1030_wteeth", "rioter": "enemy_1027_mob",
    "caster": "enemy_1011_wizard", "skullshatterer": "enemy_1500_skulsr",
}

def fetch_references():
    REFERENCES.mkdir(parents=True, exist_ok=True)
    sources = []
    board = Image.new("RGB", (960, 420), "#26303c")
    draw = ImageDraw.Draw(board)
    for index, (name, enemy_id) in enumerate(ENEMIES.items()):
        url = f"https://raw.githubusercontent.com/fexli/ArknightsResource/main/enemy/{enemy_id}.png"
        path = REFERENCES / f"{name}.png"
        urllib.request.urlretrieve(url, path)
        im = Image.open(path).convert("RGBA")
        im.thumbnail((145, 270))
        board.paste(im, (index * 160 + (160-im.width)//2, 55), im)
        draw.text((index * 160 + 5, 15), name, fill="white")
        sources.append({"asset": name, "url": url, "kind": "Arknights original reference; rights remain with Hypergryph"})
    url = "https://raw.githubusercontent.com/fexli/ArknightsResource/main/mapreview/main_01-10.png"
    try:
        urllib.request.urlretrieve(url, REFERENCES / "chernobog_map.png")
        sources.append({"asset": "map reference", "url": url})
    except Exception as exc:
        print("map reference download failed:", exc)
    board.save(REFERENCES / "enemy_reference_board.png")
    (REFERENCES / "sources.json").write_text(json.dumps(sources, indent=2), encoding="utf-8")
    print("references downloaded", len(sources))

def pack_enemies(enemy_sheet, source_filename='reunion_source_v2.png'):
    """Prepare a low-resolution atlas without changing the tile or item resources."""
    target = ROOT / 'resources/texture/floor2'
    target.mkdir(parents=True, exist_ok=True)
    if Path(enemy_sheet).resolve() != (SOURCES/source_filename).resolve():
        shutil.copy2(enemy_sheet, SOURCES/source_filename)
    sprites = Image.open(enemy_sheet).convert('RGBA')
    if sprites.width % 4 or sprites.height % 6:
        raise ValueError('Enemy source must have a regular 4-column, 6-row grid')
    cell_w, cell_h = sprites.width // 4, sprites.height // 6
    if cell_w != cell_h:
        raise ValueError('Sprite source grid must have square cells')
    # The generated last two rows use uneven whitespace. Extract complete
    # character bands, then pack silhouettes with ONE uniform scale per actor.
    # Alpha threshold is used only to measure crop bounds; image alpha is retained.
    bands = [(0,256),(256,512),(512,768),(768,1008),(1008,1232),(1232,1536)]
    for row, name in enumerate(ENEMIES):
        if name == 'skullshatterer' and (SOURCES/'squad_assets.json').exists():
            # Keep the current shared Skullshatterer art when rebuilding chapter two.
            from pack_squad_assets import pack_skull
            pack_skull()
            continue
        size = 32 # Body proportions are designed in the source, not enlarged per enemy.
        atlas = Image.new('RGBA', (size * 4, size))
        extracted = []
        for col in range(4):
            top,bottom = bands[row] if '_v2' in source_filename else (row*256,(row+1)*256)
            top,bottom = round(top*cell_h/256),round(bottom*cell_h/256)
            frame = sprites.crop((col*cell_w,top,(col+1)*cell_w,bottom))
            bounds = frame.getchannel('A').point(lambda a:255 if a>=128 else 0).getbbox()
            if bounds is None:
                raise ValueError(f'Empty {name} frame {col}')
            extracted.append(frame.crop(bounds))
        height = 14 if name == 'hound' else 26 if name == 'skullshatterer' else 22
        scale = min(height/max(frame.height for frame in extracted[:3]), 28/max(frame.width for frame in extracted))
        for col in range(4):
            frame = extracted[col]
            width,height = max(1,round(frame.width*scale)),max(1,round(frame.height*scale))
            frame = frame.resize((width,height), Image.Resampling.NEAREST)
            atlas.paste(frame, (col*size+(size-width)//2,29-height))
        atlas.save(target / f'reunion_{name}.png')
        frames = ['[gd_resource type="SpriteFrames" format=3]\n',
                  f'[ext_resource type="Texture2D" path="res://resources/texture/floor2/reunion_{name}.png" id="1"]\n']
        for i in range(4):
            frames.append(f'[sub_resource type="AtlasTexture" id="f{i}"]\natlas = ExtResource("1")\nregion = Rect2({i*size}, 0, {size}, {size})\n')
        frames.append('[resource]\nanimations = [{"frames": [{"duration": 1.0, "texture": SubResource("f0")}, {"duration": 1.0, "texture": SubResource("f1")}, {"duration": 1.0, "texture": SubResource("f2")}, {"duration": 1.0, "texture": SubResource("f1")}], "loop": true, "name": &"move", "speed": 7.0}, {"frames": [{"duration": 1.0, "texture": SubResource("f3")}], "loop": false, "name": &"death", "speed": 4.0}]\n')
        out_dir = ROOT / 'resources/animation/reunion'
        out_dir.mkdir(parents=True, exist_ok=True)
        (out_dir / f'reunion_{name}_frames.tres').write_text('\n'.join(frames),encoding='utf-8')
    preview = Image.new('RGBA',(384,352),(29,35,45,255))
    player = Image.open(ROOT/'resources/texture/W.png').convert('RGBA').crop((0,192,32,224))
    preview.alpha_composite(player.resize((64,64),Image.Resampling.NEAREST),(16,0))
    for row,name in enumerate(ENEMIES):
        src=Image.open(target/f'reunion_{name}.png')
        src=src.resize((src.width*2,src.height*2),Image.Resampling.NEAREST)
        preview.alpha_composite(src,(96, row*48 if row<5 else 256))
    preview.save(target/'enemy_atlas_preview.png')
    metrics = {'player': _frame_metrics(player)}
    for name in ENEMIES:
        image = Image.open(target/f'reunion_{name}.png').convert('RGBA')
        metrics[name] = {'cell':[32,32], 'frames':[
            _frame_metrics(image.crop((col*32,0,(col+1)*32,32))) for col in range(4)
        ]}
    report = ROOT.parent / '_artifacts' / 'floor2_assets' / 'sprite_metrics.json'
    report.parent.mkdir(parents=True, exist_ok=True)
    report.write_text(json.dumps(metrics,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print('Packed6 native32px atlases; player comparison preview saved')

def _frame_metrics(frame):
    """Measure visible silhouettes without changing production RGBA pixels."""
    box=frame.getchannel('A').point(lambda a:255 if a>=128 else 0).getbbox()
    return {'cell':[32,32], 'visible_bbox':box, 'visible_size':[box[2]-box[0],box[3]-box[1]]}

def pack(enemy_sheet, tile_sheet):
    target = ROOT / 'resources/texture/floor2'
    pack_enemies(enemy_sheet, source_filename='reunion_source.png')
    if Path(tile_sheet).resolve() != (SOURCES/'chernobog_source.png').resolve():
        shutil.copy2(tile_sheet, SOURCES/'chernobog_source.png')
    tiles = Image.open(tile_sheet).convert('RGBA')
    # Tool output resolution may vary; each grid cell is resampled independently.
    tile_atlas = Image.new('RGBA', (64,64))
    for y in range(4):
        for x in range(4):
            tile = tiles.crop((x*tiles.width//4+14,y*tiles.height//4+14,(x+1)*tiles.width//4-14,(y+1)*tiles.height//4-14))
            tile_atlas.paste(tile.resize((16,16),Image.Resampling.NEAREST),(x*16,y*16))
    tile_atlas.save(target / 'chernobog_tiles.png')
    icons = {'medkit': (0,0), 'battery': (1,0), 'damage': (2,0)}
    # Reuse project-native pickup icons rather than replacing the established icon set.
    for name, (x,y) in icons.items():
        source = ROOT / ('resources/texture/heart.png' if name == 'medkit' else 'resources/texture/def.png' if name == 'battery' else 'resources/texture/ui_items.png')
        icon = Image.open(source).convert('RGBA')
        if name == 'damage':
            icon = icon.crop((0,0,16,16))
        icon.save(target / f'{name}.png')
    for name, pickup_type, fields in [('medkit',4,'heal_amount = 1'),('battery',3,'shield_cells = 2'),('damage',5,'permanent_damage = 1')]:
        names = {'medkit':'应急医疗包 · 恢复1生命','battery':'战术电池 · 补充2护盾','damage':'穿甲弹 · 本局伤害+1'}
        content = f'''[gd_resource type="Resource" script_class="PickupConfig" format=3]
[ext_resource type="Script" path="res://resources/pickups/pickup_config.gd" id="1"]
[ext_resource type="Texture2D" path="res://resources/texture/floor2/{name}.png" id="2"]
[resource]
script = ExtResource("1")
pickup_type = {pickup_type}
display_name = "{names[name]}"
icon_texture = ExtResource("2")
duration = 0.0
fire_rate_multiplier = 0.5
{fields}
'''
        (ROOT / f'resources/pickups/pickup_{name}.tres').write_text(content,encoding='utf-8')
    print('packed 6 animated atlases,16 tiles,3 new pickup configurations')

if __name__ == "__main__":
    import sys
    if len(sys.argv)==3 and sys.argv[1]=='--pack-enemies':
        pack_enemies(sys.argv[2])
    elif len(sys.argv)==3:
        pack(*sys.argv[1:])
    else:
        fetch_references()
