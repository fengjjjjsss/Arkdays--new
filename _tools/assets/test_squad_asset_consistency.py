"""Validate directional head continuity, moving legs and the Skullshatterer atlas.

Optional --baseline points to an external before-image directory. --output stores
comparison images, playback GIFs and metrics outside the repository.
"""
from pathlib import Path
import argparse
import json
import numpy as np
from PIL import Image, ImageDraw
from pack_skull_walk import (
    ATLAS, BACK_ORDER, CELL as SKULL_CELL, COLUMNS, FOOT,
    FRONT_ORDER, GEN, LAUNCHER_SIZE, TEXTURES, WALK, load_art, place,
    walk_cell, walk_pose,
)

ROOT = Path(__file__).resolve().parents[2]
CELL = 128


def tile(image, row, col):
    return image.crop((col*CELL,row*CELL,(col+1)*CELL,(row+1)*CELL))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline', type=Path)
    parser.add_argument('--output', type=Path,
                        default=ROOT.parent/'_artifacts/party_art_refine')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    report = {}
    for name, split, idle_row, idle_cols in [
            ('w',80,5,[1,0,3,2]), ('kingslayer',78,13,[0,1,3,2])]:
        image = Image.open(ROOT/f'resources/texture/squad/{name}.png').convert('RGBA')
        data = np.asarray(image)
        assert set(np.unique(data[:,:,3])) == {0,255}, name+' soft alpha'
        assert len(np.unique(data[data[:,:,3]>0,:3],axis=0)) <= 96, name+' palette'
        before = (Image.open(args.baseline/f'{name}_before.png').convert('RGBA')
                  if args.baseline else None)
        rows = []
        for row in range(4):
            frames = [np.asarray(tile(image,row,col)) for col in range(8)]
            master = frames[0][:split]
            assert all(np.array_equal(master,f[:split]) for f in frames), name+' upper drift'
            idle = np.asarray(tile(image,idle_row,idle_cols[row]))
            assert np.array_equal(master,idle[:split]), name+' idle head mismatch'
            lower_count = len({f[split:].tobytes() for f in frames})
            assert lower_count >= 4, name+' leg cycle lost'
            heights = [tile(image,row,col).getbbox()[3]-tile(image,row,col).getbbox()[1]
                       for col in range(8)]
            assert max(heights)-min(heights) <= 1, name+' body height drift'
            row_report = {'upper_adjacent_changed_pixels':0,
                          'idle_upper_changed_pixels':0,
                          'distinct_leg_poses':lower_count,'height_px':heights}
            if before:
                old = [np.asarray(tile(before,row,col)) for col in range(8)]
                row_report['before_upper_adjacent_changed_pixels'] = [
                    int(np.any(old[i][:split]!=old[(i+1)%8][:split],axis=2).sum())
                    for i in range(8)]
                old_idle=np.asarray(tile(before,idle_row,idle_cols[row]))
                row_report['before_idle_upper_changed_pixels']=int(
                    np.any(old[0][:split]!=old_idle[:split],axis=2).sum())
            rows.append(row_report)
        report[name] = rows
        if before:
            board=Image.new('RGB',(1280,4*290),'#26303b')
            draw=ImageDraw.Draw(board)
            for row in range(4):
                draw.text((4,row*290+4),f'{name}: before / after / idle after; direction row {row}',fill='white')
                for line,sheet in enumerate([before,image]):
                    for col in range(8):
                        frame=tile(sheet,row,col)
                        board.paste(frame,(col*128,row*290+20+line*128),frame)
                idle=tile(image,idle_row,idle_cols[row]).resize((256,256),Image.Resampling.NEAREST)
                board.paste(idle,(1024,row*290+20),idle)
            board.save(args.output/f'{name}_comparison.png')
            views=[]
            for col in range(8):
                view=Image.new('RGB',(4*256,2*256),'#26303b')
                for row in range(4):
                    for line,sheet in enumerate([before,image]):
                        frame=tile(sheet,row,col).resize((256,256),Image.Resampling.NEAREST)
                        view.paste(frame,(row*256,line*256),frame)
                views.append(view)
            views[0].save(args.output/f'{name}_comparison.gif',save_all=True,
                          append_images=views[1:],duration=74,loop=0)
    with Image.open(ATLAS) as skull, Image.open(WALK) as source:
        assert set(np.unique(np.asarray(skull)[:, :, 3])) == {0, 255}, 'skull alpha'
        native_frames = 0
        front_height = max(walk_cell(source, 0, n).height for n in FRONT_ORDER if n != 'together')
        for row, order in enumerate((FRONT_ORDER, BACK_ORDER)):
            for col, original in enumerate(order):
                if original == 'together':
                    together = load_art(GEN / 'skullshatterer_walk_together.png')
                    together = together.crop(together.getbbox())
                    base = place(together, front_height / together.height)
                else:
                    base = place(walk_cell(source, row, original))
                    native_frames += 1
                index = 8 * row + col
                x, y = index % COLUMNS * SKULL_CELL, index // COLUMNS * SKULL_CELL
                tile_image = skull.crop((x, y, x + SKULL_CELL, y + SKULL_CELL))
                reference = walk_pose(base, back=row == 1)
                assert tile_image.getbbox()[3] == FOOT[1], 'skull feet shifted during proportion changes'
                assert np.array_equal(np.asarray(tile_image), np.asarray(reference)), (
                    f'skull frame {row + 1}:{original} differs from the registered head and body layers')
        downed = skull.crop((5 * SKULL_CELL, 2 * SKULL_CELL, 6 * SKULL_CELL, 3 * SKULL_CELL))
        assert downed.getbbox()[3] == FOOT[1], 'skull downed pose shifted off the ground'
        report['skull_native_frames'] = native_frames
    with Image.open(TEXTURES / 'skull_launcher.png') as launcher:
        assert launcher.size == LAUNCHER_SIZE and launcher.getbbox(), 'skull launcher packing'
    (args.output/'metrics.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    print(json.dumps(report))
    print('SQUAD_ASSET_CONSISTENCY_PASS')


if __name__=='__main__':
    main()
