"""Square 16px surface animations: periodic fills join seamlessly, open sides get straight rims; original sand palette."""
from pathlib import Path
import re
import base64
import struct
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'resources/texture/floor3/wasteland_decor.png'
EVIDENCE = ROOT.parent / '_artifacts/seamless_tiles_merchant'
C = [tuple(bytes.fromhex(c))+(255,) for c in
     ['d8c37c','cfb974','e0cf8c','eadda0','bda766','9d8349','6f6a60','3a3730','1a1712','e8c25a','8a8069']]
DIRS = [(0,-1,1),(1,0,2),(0,1,4),(-1,0,8)]


def surface(row, x, y, frame):
    """Fill pattern; every term is periodic in 16px so same-type neighbours join seamlessly."""
    if row == 0:  # 流沙：铺满方格的沙纹，整体向右下缓慢流动
        u = (x+frame*4) % 16
        v = (y+frame*4) % 16
        if (u+v*2) % 8 == 0:
            return C[4]
        return C[1] if (u*3+v) % 16 < 2 else C[0]
    if row == 1:  # 余烬通风口：深色格栅，缝里余烬明灭
        if y % 4 == 0:
            return C[8]
        if y % 4 == 2 and (x+frame*4+(y//4)*5) % 16 < 3:
            return C[9]
        return C[7] if (x+y) % 8 else C[10]
    if row == 2:  # 警示传送带：黑黄斜纹整体平移，与地面警示瓦片同色
        return C[9] if (x+y+frame*4) % 8 < 4 else C[8]
    # 矿物反光：灰色矿板，晶面高光轮流闪烁
    color = C[6] if (x+y*2) % 8 < 5 else C[7]
    if (x*2-y) % 16 < 2:
        color = C[4] if (x+y+frame*4) % 16 < 4 else C[10]
    return color


def tile(row, mask, frame):
    """Full 16px square; unconnected sides get a straight 1px rim, connected sides stay open."""
    im = Image.new('RGBA',(16,16),C[0])
    rim = C[4] if row == 0 else C[8]
    for y in range(16):
        for x in range(16):
            edge = ((x == 0 and not mask & 8) or (x == 15 and not mask & 2) or
                    (y == 0 and not mask & 1) or (y == 15 and not mask & 4))
            im.putpixel((x,y),rim if edge else surface(row,x,y,frame))
    return im


def build():
    """Verify all frame edges, every neighbour pair, and exact source palette."""
    atlas = Image.new('RGBA',(1024,64))
    tiles = {}
    for row in range(4):
        for mask in range(16):
            for frame in range(4):
                im = tile(row,mask,frame)
                tiles[row,mask,frame] = im
                atlas.paste(im,((mask*4+frame)*16,row*16))
            for k in range(16):
                for point,bit in [((0,k),8),((15,k),2),((k,0),1),((k,15),4)]:
                    if not mask & bit:
                        assert len({tiles[row,mask,f].getpixel(point) for f in range(4)}) == 1
        # 相连两侧逐帧连续：把左/上邻格的末列/末行延伸一像素，必须等于本格周期图案。
        for a in range(16):
            for f in range(4):
                for k in range(1,15):
                    if a & 2:
                        assert tiles[row,a,f].getpixel((15,k)) == surface(row,15,k,f)
                        assert surface(row,16,k,f) == surface(row,0,k,f)
                    if a & 4:
                        assert tiles[row,a,f].getpixel((k,15)) == surface(row,k,15,f)
                        assert surface(row,k,16,f) == surface(row,k,0,f)
    source = Image.open(ROOT/'resources/texture/floor3/wasteland_tiles.png').convert('RGBA')
    assert set(atlas.getdata()) <= set(source.getdata())
    atlas.save(OUT)
    text = '[gd_resource type="TileSet" format=3]\n\n[ext_resource type="Texture2D" path="res://resources/texture/floor3/wasteland_decor.png" id="1"]\n\n'
    text += '[sub_resource type="TileSetAtlasSource" id="DecorAtlas"]\ntexture = ExtResource("1")\ntexture_region_size = Vector2i(16, 16)\n'
    for row in range(4):
        for mask in range(16):
            key = f'{mask*4}:{row}'
            text += f'{key}/animation_columns = 4\n{key}/animation_speed = 4.0\n'
            for frame in range(4):
                text += f'{key}/animation_frame_{frame}/duration = 1.0\n'
            text += f'{key}/0 = 0\n'
    text += '\n[resource]\ntile_size = Vector2i(16, 16)\nsources/0 = SubResource("DecorAtlas")\n'
    (ROOT/'resources/floor3_decor_tileset.tres').write_text(text,encoding='utf-8')
    EVIDENCE.mkdir(parents=True,exist_ok=True)
    preview = Image.new('RGBA',(128,128))
    for row in range(4):
        for y in range(2):
            for x in range(8):
                mask = (1 if y else 0)|(4 if not y else 0)|(8 if x else 0)|(2 if x < 7 else 0)
                preview.paste(tile(row,mask,0),(x*16,(row*2+y)*16))
    preview.resize((768,768),Image.Resampling.NEAREST).save(EVIDENCE/'connected_surface_preview.png')
    print('64 connected square tiles x 4 frames; fixed-edge, seam and source-palette checks PASS')


def place():
    """Replace only existing visual layer bytes; original nodes remain exact."""
    for path in (ROOT/'scene').rglob('*.tscn'):
        raw = path.read_bytes()
        if b'WastelandAnimatedDecor' not in raw:
            continue
        text = raw.decode('utf-8')
        data = re.search(r'\[node name="GroundTileMapLayer"[^\n]*\][\s\S]*?tile_map_data = PackedByteArray\(([^)]+)\)',text).group(1).strip()
        raw_ground = base64.b64decode(data.strip('"')) if data.startswith('"') else bytes(int(n.strip()) for n in data.split(',') if n.strip())
        cells = list(struct.iter_unpack('<hhhhhh',raw_ground[2:]))
        ground = {(x,y) for x,y,source,ax,ay,alt in cells if source == 0 and ay == 0 and 0 <= ax < 8}
        used = {}
        for row,(width,height) in enumerate([(4,2),(3,2),(4,1),(3,2)]):
            candidates = []
            for x,y in sorted(ground,key=lambda v:(v[1],v[0])):
                patch = {(x+dx,y+dy) for dx in range(width) for dy in range(height)}
                margin = {(xx+dx,yy+dy) for xx,yy in patch for dx,dy in [(0,0),(-1,0),(1,0),(0,-1),(0,1)]}
                if patch <= ground and not margin.intersection(used):
                    candidates.append(patch)
            if not candidates:
                from collections import Counter
                raise RuntimeError(f'No patch {row}: {path}; cells={Counter(v[2:] for v in cells).most_common(12)}')
            patch = candidates[min(len(candidates)-1,int(len(candidates)*(row+1)/5))]
            used.update({p:row for p in patch})
        packed = bytearray(b'\x00\x00')
        for (x,y),row in sorted(used.items(),key=lambda v:(v[0][1],v[0][0])):
            mask = sum(bit for dx,dy,bit in DIRS if used.get((x+dx,y+dy)) == row)
            packed.extend(struct.pack('<hhhhhh',x,y,0,mask*4,row,0))
        old = re.search(rb'\[node name="WastelandAnimatedDecor"[\s\S]*',raw).group(0)
        new = re.sub(rb'tile_map_data = PackedByteArray\("[^"]+"\)',b'tile_map_data = PackedByteArray("'+base64.b64encode(packed)+b'")',old)
        path.write_bytes(raw.replace(old,new))
        assert path.read_bytes().replace(new,old) == raw
        print(path.relative_to(ROOT),len(used),'connected cells; other bytes unchanged')


if __name__ == '__main__':
    build()
    place()
