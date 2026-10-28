"""Deterministically pack an ImageGen Centurion 4x4 sheet; never draws new art."""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
from PIL import Image, ImageDraw
from pack_chapter3_assets import register_offset
ROOT = Path(__file__).resolve().parents[2]
TEX = ROOT / "resources/texture/floor3"
SOURCE = ROOT / "art_source/generated/floor3/centurion_imagegen.png"
OUTPUT = TEX / "centurion.png"
PREVIEW = ROOT.parent / "_artifacts/character_tile_details/centurion_preview.png"
MANIFEST = ROOT / "docs/centurion_asset_manifest.json"
NAMES = ["front_walk_0", "front_walk_1", "back_walk_0", "back_walk_1", "left_walk_0", "left_walk_1", "right_walk_0", "right_walk_1", "plant_windup", "plant", "slash_windup", "slash", "charge_windup", "spin_0", "spin_1", "down"]
REFERENCE_URL = "https://raw.githubusercontent.com/fexli/ArknightsResource/main/enemy/enemy_1501_demonk.png"
def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source")
    parser.add_argument("--prompt-file")
    args = parser.parse_args()
    SOURCE.parent.mkdir(parents=True, exist_ok=True)
    if args.source:
        shutil.copyfile(args.source, SOURCE)
    old = json.loads(MANIFEST.read_text(encoding="utf-8")) if MANIFEST.exists() else {}
    prompt = Path(args.prompt_file).read_text(encoding="utf-8") if args.prompt_file else old.get("prompt", "")
    original = Image.open(SOURCE).convert("RGBA")
    original.putalpha(original.getchannel("A").point(lambda a: 255 if a >= 128 else 0))
    width, height = original.size
    crops, frames = [], []
    # Generation is authored as 4x4; find blank-column/row separators near nominal boundaries.
    alpha = original.getchannel("A")
    cuts = []
    for axis, length in [(0, width), (1, height)]:
        line = [0]
        for i in range(1, 4):
            nominal = round(i * length / 4)
            candidates = []
            for v in range(nominal - length // 32, nominal + length // 32 + 1):
                box = (v, 0, v+1, height) if axis == 0 else (0, v, width, v+1)
                if alpha.crop(box).getbbox() is None:
                    candidates.append(v)
            line.append(min(candidates, key=lambda v: abs(v-nominal)) if candidates else nominal)
        line.append(length)
        cuts.append(line)
    for row in range(4):
        for col in range(4):
            tile = original.crop((cuts[0][col], cuts[1][row], cuts[0][col+1], cuts[1][row+1]))
            # Discard detached spill pixels from neighbouring cells, never redraw the figure.
            pixels = tile.load()
            remaining = {(x,y) for y in range(tile.height) for x in range(tile.width) if pixels[x,y][3]}
            components = []
            while remaining:
                seed = remaining.pop()
                component, stack = {seed}, [seed]
                while stack:
                    x,y = stack.pop()
                    for dx in (-1,0,1):
                        for dy in (-1,0,1):
                            point = (x+dx,y+dy)
                            if point in remaining:
                                remaining.remove(point)
                                component.add(point)
                                stack.append(point)
                components.append(component)
            if components:
                main_component = max(components,key=len)
                for component in components:
                    if len(component) < len(main_component) * 0.015:
                        for point in component:
                            pixels[point] = (0,0,0,0)
            box = tile.getchannel("A").getbbox()
            if box is None:
                raise ValueError(f"Empty action {NAMES[len(frames)]}")
            crops.append([cuts[0][col]+box[0], cuts[1][row]+box[1], cuts[0][col]+box[2], cuts[1][row]+box[3]])
            frames.append(tile.crop(box))
    scale = min(42/max(f.height for f in frames[:8]), 60/max(f.width for f in frames), 55/max(f.height for f in frames))
    sheet = Image.new("RGBA", (1024, 64))
    bounds, anchors = [], []
    resized = [frame.resize((max(1,round(frame.width*scale)), max(1,round(frame.height*scale))), Image.Resampling.NEAREST) for frame in frames]
    # Each two-frame walk (front/back/left/right) registers its second pose on the
    # first pose's head and shoulders, so the loop steps in place instead of jumping.
    walk_offsets = {index+1: register_offset(resized[index], resized[index+1], search=12) for index in range(0, 8, 2)}
    placed = {}
    for index, frame in enumerate(resized):
        # Common feet baseline; centered full silhouette leaves sword motion inside frame.
        # Reviewed body midpoints in the generated source, excluding the oversized weapon.
        source_body_x = [220,514,802,1090,204,523,805,1117,210,509,830,1090,221,536,806,1130]
        anchor = frame.width/2 if index == 15 else (source_body_x[index]-crops[index][0])*scale
        x, y = max(1,min(63-frame.width,round(32-anchor))), 58-frame.height
        if index in walk_offsets:
            x = max(1,min(63-frame.width,placed[index-1]+walk_offsets[index]))
        placed[index] = x
        sheet.alpha_composite(frame, (index*64+x, y))
        bounds.append([x,y,x+frame.width,y+frame.height])
        anchors.append([round(x+anchor,2),58])
    result = sheet.convert("RGB").quantize(colors=32,method=Image.Quantize.MEDIANCUT,dither=Image.Dither.NONE).convert("RGBA")
    result.putalpha(sheet.getchannel("A"))
    result.putdata([p if p[3] else (0,0,0,0) for p in result.get_flattened_data()])
    # Preserve every cluster and silhouette; lift existing armour tone separation
    # slightly rather than filtering/resampling the 42px authored figure.
    result.putdata([tuple(min(255, round(26+(v-26)*1.14)) if v>26 else v for v in p[:3])+(p[3],) if p[3] else (0,0,0,0) for p in result.get_flattened_data()])
    result.save(OUTPUT, optimize=True)
    # Preview contains only enlarged already-authored frames and labels.
    board = Image.new("RGBA", (1024, 4*286), (224,219,199,255))
    draw = ImageDraw.Draw(board)
    for i,name in enumerate(NAMES):
        x,y=(i%4)*256,(i//4)*286
        frame=result.crop((i*64,0,(i+1)*64,64))
        board.alpha_composite(frame.resize((256,256),Image.Resampling.NEAREST),(x,y+20))
        draw.text((x+8,y+5),f"{i}: {name}",fill=(25,25,25,255))
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    board.save(PREVIEW, optimize=True)
    reference = ROOT/"art_source/references/floor3/centurion_original.png"
    manifest = {"schema_version":1,"enemy_id":"enemy_1501_demonk","enemy_name":"Sarkaz Centurion / 萨卡兹百夫长","source_url":REFERENCE_URL,"source_provenance":"Original Arknights enemy illustration mirrored by fexli/ArknightsResource; reference only. Animation poses reconstructed with ImageGen.","reference":str(reference.relative_to(ROOT)).replace("\\","/"),"reference_sha256":sha(reference),"generated_source":str(SOURCE.relative_to(ROOT)).replace("\\","/"),"generated_sha256":sha(SOURCE),"output":str(OUTPUT.relative_to(ROOT)).replace("\\","/"),"sha256":sha(OUTPUT),"preview":str(PREVIEW).replace("\\","/"),"sheet_px":[1024,64],"frame_px":[64,64],"frame_count":16,"frames":NAMES,"foot_anchor":[32,58],"source_crops":crops,"frame_bounds":bounds,"scale":scale,"palette_colors":len({p[:3] for p in result.get_flattened_data() if p[3]}),"alpha_values":sorted(set(result.getchannel("A").get_flattened_data())),"resize":"nearest","palette_method":"32 colors median cut, no dithering","tool":"image_gen.imagegen","prompt":prompt}
    manifest['preview'] = str(PREVIEW).replace('\\','/')
    manifest.update(armour_contrast="1.14 above channel value 26; shadows and pixel clusters preserved", source_sheet_px=list(original.size), source_body_x=[220,514,802,1090,204,523,805,1117,210,509,830,1090,221,536,806,1130], frame_body_anchors=anchors, anchor_method="Reviewed body center, sword excluded; bounded to keep entire weapon inside cell", enemy_identity_url="https://raw.githubusercontent.com/ArknightsAssets/ArknightsGamedata/master/en/gamedata/excel/enemy_handbook_table.json")
    assert manifest["alpha_values"] == [0,255]
    assert all(result.crop((i*64,0,(i+1)*64,64)).getbbox() for i in range(16))
    MANIFEST.write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+"\n",encoding="utf-8",newline="\n")
    print(json.dumps({k:manifest[k] for k in ("output","sha256","sheet_px","scale","palette_colors","alpha_values","frame_bounds")}))
if __name__ == "__main__":
    main()
