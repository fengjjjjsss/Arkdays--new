"""Pack approved squad source art into 64px bodies and 128px cells.
Previews live outside the project. Rebuild without arguments after initial ingest.
"""
from pathlib import Path
import argparse, hashlib, json, shutil
import numpy as np
from PIL import Image
ROOT=Path(__file__).resolve().parents[2]
SRC=ROOT/'art_source/sources'
GEN=ROOT/'art_source/generated/squad'
OUT=ROOT.parent/'_artifacts/party_art_refine'
CELL=128
BODY=64

def binary(image):
    data=np.array(image.convert('RGBA'))
    data[:,:,3]=np.where(data[:,:,3]>=128,255,0)
    data[data[:,:,3]==0,:3]=0
    return Image.fromarray(data)

def components(row,count):
    """Separate interleaved capes without cutting through another sprite."""
    data=np.array(row);live=data[:,:,3]>0;seen=np.zeros(live.shape,dtype=bool);groups=[]
    for yy,xx in zip(*np.nonzero(live)):
        if seen[yy,xx]:continue
        stack=[(int(yy),int(xx))];seen[yy,xx]=True;pixels=[]
        while stack:
            y,x=stack.pop();pixels.append((y,x))
            for ny,nx in [(y-1,x),(y+1,x),(y,x-1),(y,x+1)]:
                if 0<=ny<row.height and 0<=nx<row.width and live[ny,nx] and not seen[ny,nx]:
                    seen[ny,nx]=True;stack.append((ny,nx))
        if len(pixels)>100:groups.append(pixels)
    if len(groups)!=count:raise ValueError(f'Expected {count} separate bodies, got {len(groups)}')
    groups.sort(key=lambda g:sum(x for y,x in g)/len(g));frames=[]
    for group in groups:
        isolated=np.zeros_like(data)
        for y,x in group:isolated[y,x]=data[y,x]
        frame=Image.fromarray(isolated);frames.append(frame.crop(frame.getbbox()))
    return frames

def extract(path,counts):
    image=binary(Image.open(path))
    if (np.array(image)[:,:,3]==0).mean()<.2:
        raise ValueError('Source lacks transparency: '+str(path))
    occupied=(np.array(image)[:,:,3]>0).sum(1)>8
    runs=[];start=None
    for y,live in enumerate(np.append(occupied,False)):
        if live and start is None:start=y
        elif not live and start is not None:
            if y-start>10:runs.append((start,y))
            start=None
    if len(runs)!=len(counts):raise ValueError('Row count mismatch: '+str(runs))
    rows=[]
    for (top,bottom),count in zip(runs,counts):
        row=image.crop((0,top,image.width,bottom))
        weights=(np.array(row)[:,:,3]>0).sum(0);cuts=[0]
        for col in range(1,count):
            nominal=round(image.width*col/count)
            candidates=[x for x in range(max(cuts[-1]+10,nominal-image.width//(count*2)),min(image.width-1,nominal+image.width//(count*2))) if weights[x]<=2]
            if not candidates:
                rows.append(components(row,count))
                break
            cuts.append(min(candidates,key=lambda x:abs(x-nominal)))
        if len(cuts)!=count:continue
        cuts.append(image.width);frames=[]
        for left,right in zip(cuts,cuts[1:]):
            frame=row.crop((left,0,right,row.height))
            if frame.getbbox() is None:raise ValueError('Empty frame')
            frames.append(frame.crop(frame.getbbox()))
        rows.append(frames)
    return rows

def stabilize_upper(atlas,name):
    """Reuse reviewed upper-body pixels; eight leg poses retain their motion.

    Image-generated frames redraw the face, costume and body center independently.
    Feet are allowed to change during the gait; the head and waist are not.
    Idle uses the same directional upper-body master, eliminating size jumps.
    """
    split=80 if name=='w' else 78
    idle_row=5 if name=='w' else 13
    idle_to_walk=[1,0,3,2] if name=='w' else [0,1,3,2]
    for row in range(4):
        master=atlas.crop((0,row*CELL,CELL,row*CELL+split))
        for col in range(1,8):
            atlas.paste(master,(col*CELL,row*CELL))
        idle_col=idle_to_walk.index(row)
        atlas.paste(master,(idle_col*CELL,idle_row*CELL))
    return atlas

def restore_skull_coat(atlas):
    """Restore missing coat sides behind the preserved hands, using its palette.

    The weapon-free derivative shortened the coat to a narrow, straight vest.
    The original reference has flared coat sides underneath both upper arms.
    Small panels follow that contour and never overwrite existing character pixels.
    """
    from PIL import ImageDraw
    palette_tile=atlas.crop((0,0,CELL,CELL))
    outline=palette_tile.getpixel((76,83))
    coat=palette_tile.getpixel((76,75))
    light=palette_tile.getpixel((54,83))
    for col in range(3):
        tile=atlas.crop((col*CELL,0,(col+1)*CELL,CELL))
        under=Image.new('RGBA',(CELL,CELL))
        draw=ImageDraw.Draw(under)
        draw.polygon([(50,78),(58,80),(58,87),(55,91),(46,92),(47,87)],fill=outline)
        draw.polygon([(51,80),(56,82),(56,87),(53,90),(48,90),(49,86)],fill=coat)
        draw.line([(50,87),(49,89),(53,89)],fill=light,width=1)
        draw.polygon([(73,80),(81,79),(84,86),(87,91),(77,92),(73,88)],fill=outline)
        draw.polygon([(75,82),(80,81),(82,86),(84,90),(78,90),(75,87)],fill=coat)
        draw.line([(80,87),(82,89),(78,89)],fill=light,width=1)
        under.alpha_composite(tile)
        atlas.paste(under,(col*CELL,0))
    return atlas

def export(name,rows,scales,animations,domain='squad'):
    colors=np.concatenate([np.array(f)[np.array(f)[:,:,3]>0,:3] for row in rows for f in row])
    palette=Image.fromarray(colors.reshape(1,-1,3)).quantize(colors=96,dither=Image.Dither.NONE)
    atlas=Image.new('RGBA',(CELL*8,CELL*len(rows)));bounds=[]
    for y,row in enumerate(rows):
        for x,f in enumerate(row):
            s=scales[y]
            frame=f.resize((max(1,round(f.width*s)),max(1,round(f.height*s))),Image.Resampling.NEAREST)
            rgba=frame.convert('RGB').quantize(palette=palette,dither=Image.Dither.NONE).convert('RGBA')
            rgba.putalpha(frame.getchannel('A'))
            weights=(np.array(f)[max(0,f.height-round(f.height*.16)):,:,3]>0).sum(0)
            cx=float((weights*np.arange(f.width)).sum()/max(1,weights.sum()))
            left=round(64-cx*s);top=96-rgba.height
            if not(0<=left and 0<=top and left+rgba.width<=CELL and top+rgba.height<=CELL):raise ValueError(f'Clipped {name} {y},{x}')
            atlas.alpha_composite(rgba,(x*CELL+left,y*CELL+top));bounds.append([left,top,rgba.width,rgba.height])
    if name in ['w','kingslayer']:atlas=stabilize_upper(atlas,name)
    if name=='kingslayer':
        # Neutral endpoints bridge to the reviewed directional idle.  All six
        # interior attack poses keep their independently animated arms/blades.
        for row,idle_col in enumerate([0,1,3,2]):
            neutral=atlas.crop((idle_col*CELL,13*CELL,(idle_col+1)*CELL,14*CELL))
            for col in [0,7]:atlas.paste(neutral,(col*CELL,(row+4)*CELL))
    if name=='reunion_skullshatterer':atlas=restore_skull_coat(atlas)
    pixels=np.array(atlas);live=pixels[:,:,3]>0;padded=np.pad(live,1)
    neighbors=np.zeros_like(live,dtype='uint8')
    for dy in range(3):
        for dx in range(3):
            if (dx,dy)!=(1,1):neighbors+=padded[dy:dy+live.shape[0],dx:dx+live.shape[1]]
    pixels[live&(neighbors==0)]=0;atlas=Image.fromarray(pixels)
    texture=f'resources/texture/{domain}/{name}.png';atlas.save(ROOT/texture,optimize=True)
    lines=['[gd_resource type="SpriteFrames" format=3]','',f'[ext_resource type="Texture2D" path="res://{texture}" id="1"]']
    for i in sorted(set(i for ids,_,_ in animations.values() for i in ids)):
        lines+=['',f'[sub_resource type="AtlasTexture" id="f{i}"]','atlas = ExtResource("1")',f'region = Rect2({i%8*CELL}, {i//8*CELL}, {CELL}, {CELL})']
    entries=[]
    for action,(ids,speed,loop) in animations.items():
        frames=', '.join('{"duration": 1.0, "texture": SubResource("f%d")}'%i for i in ids)
        entries.append('{"frames": [%s], "loop": %s, "name": &"%s", "speed": %s}'%(frames,str(loop).lower(),action,speed))
    lines+=['','[resource]','animations = [',',\n'.join(entries),']','']
    target=ROOT/f'resources/animation/{"reunion" if domain=="floor2" else "squad"}/{name}_frames.tres'
    target.write_text('\n'.join(lines),encoding='utf-8')
    review=Image.new('RGB',atlas.size,'#26303b');review.paste(atlas,(0,0),atlas);review.save(OUT/f'{name}_review.png')
    views=[]
    for i in range(8):
        view=Image.new('RGB',(CELL*len(rows),CELL),'#26303b')
        for y,row in enumerate(rows):
            x=i%len(row);tile=atlas.crop((x*CELL,y*CELL,(x+1)*CELL,(y+1)*CELL));view.paste(tile,(y*CELL,0),tile)
        views.append(view.resize((view.width*2,CELL*2),Image.Resampling.NEAREST))
    views[0].save(OUT/f'{name}_actions.gif',save_all=True,append_images=views[1:],duration=110,loop=0)
    bounds=[]
    for y,row in enumerate(rows):
        for x,f in enumerate(row):
            box=atlas.crop((x*CELL,y*CELL,(x+1)*CELL,(y+1)*CELL)).getbbox()
            bounds.append([box[0],box[1],box[2]-box[0],box[3]-box[1]])
    return {'body_height_px':BODY,'cell_px':CELL,'foot_anchor_px':[64,96],'palette_limit':96,'bounds':bounds,'texture_sha256':hashlib.sha256((ROOT/texture).read_bytes()).hexdigest(),'actions':{a:{'frames':len(v[0]),'speed_fps':v[1],'loop':v[2]} for a,v in animations.items()}}

def pack_skull():
    """Shared by the squad rebuild and the original floor-two packer."""
    OUT.mkdir(parents=True,exist_ok=True)
    image=binary(Image.open(SRC/'reunion_source_v2.png'));row=image.crop((0,round(1232*image.height/1536),image.width,image.height));skull=[]
    for x in range(4):
        f=row.crop((x*image.width//4,0,(x+1)*image.width//4,row.height));skull.append(f.crop(f.getbbox()))
    s=BODY/max(f.height for f in skull[:3])
    return export('reunion_skullshatterer',[skull],[s],{'move':([0,1,2,1],7.,True),'death':([3],4.,False)},'floor2')

def main():
    global OUT
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--only',choices=['kingslayer'],help='Rebuild only Kingslayer and preserve W/Skull runtime assets.')
    for arg in ['w-move','kingslayer-move','kingslayer-attack']:p.add_argument('--'+arg,type=Path)
    args=p.parse_args()
    if args.only:OUT=ROOT.parent/'_artifacts/chapter4_animation_review/kingslayer'
    OUT.mkdir(parents=True,exist_ok=True);GEN.mkdir(parents=True,exist_ok=True)
    for value,name in [(args.w_move,'w_move_source'),(args.kingslayer_move,'kingslayer_move_source'),(args.kingslayer_attack,'kingslayer_attack_source')]:
        if value:shutil.copy2(value,SRC/(name+'.png'))
    manifest=json.loads((SRC/'squad_assets.json').read_text(encoding='utf-8')) if args.only else {'roles':{}}
    standing=extract(GEN/'standing.png',[4,4])
    original_w=extract(SRC/'w_move_source.png',[8,8,8,8,4])
    w=extract(GEN/'w_walk.png',[8]*4)+[original_w[4],standing[0]]
    s=BODY/max(f.height for r in w[:4] for f in r)
    death_scale=BODY/max(f.height for r in original_w[:4] for f in r);actions={}
    for y,d in enumerate(['up','down','left','right']):
        for prefix in ['normal','armed']:actions[f'{prefix}_{d}']=(list(range(y*8,y*8+8)),13.5,True)
    for y,d in enumerate(['down','up','right','left']):actions[f'idle_{d}']=([40+y],1.,False)
    actions.update(down=([32,33,34,35],8.,False),downed=([35],1.,False),death=([32,33,34,35],8.,False))
    idle_scale=BODY/max(f.height for f in standing[0])
    move_scales=[BODY/max(f.height for f in row) for row in w[:4]]
    if not args.only:manifest['roles']['w']=export('w',w,move_scales+[death_scale,idle_scale],actions)
    original_move=extract(SRC/'kingslayer_move_source.png',[8,8,8,8,4])
    move=extract(GEN/'kingslayer_walk.png',[8]*4)+[original_move[4]]
    attack=extract(GEN/'kingslayer_attack.png',[8]*4)
    old=extract(SRC/'kingslayer_source.png',[8]*8)
    # Legacy rolls are down/right/up/left; current sheets are down/up/left/right.
    rows=move[:4]+attack+[old[y][:4] for y in [4,6,7,5]]+[move[4],standing[1]]
    ms=BODY/max(f.height for r in move[:4] for f in r)
    ats=BODY/max(r[0].height for r in attack)
    rs=BODY/max(f.height for r in old[:4] for f in r[:4]);actions={}
    for y,d in enumerate(['down','up','left','right']):
        for prefix,row,count,speed,loop in [('normal',y,8,13.5,True),('sprint',y,8,21.,True),('attack',y+4,8,25.,False),('dodge',y+8,4,10.,False),('sprint_dodge',y+8,4,16.,False)]:
            actions[f'{prefix}_{d}']=(list(range(row*8,row*8+count)),speed,loop)
    for y,d in enumerate(['down','up','right','left']):actions[f'idle_{d}']=([104+y],1.,False)
    actions.update(down=([96,97,98,99],8.,False),downed=([99],1.,False))
    death_scale=BODY/max(f.height for r in original_move[:4] for f in r)
    idle_scale=BODY/max(f.height for f in standing[1])
    move_scales=[BODY/max(f.height for f in row) for row in move[:4]]
    manifest['roles']['kingslayer']=export('kingslayer',rows,move_scales+[ats]*4+[rs]*4+[death_scale,idle_scale],actions)
    if not args.only:manifest['roles']['skullshatterer']=pack_skull()
    sources=[SRC/n for n in ['w_move_source.png','kingslayer_move_source.png','kingslayer_attack_source.png','kingslayer_source.png','reunion_source_v2.png']]+[GEN/n for n in ['kingslayer_attack.png','w_walk.png','kingslayer_walk.png','standing.png']]
    manifest['sources']={str(f.relative_to(ROOT)).replace('\\','/'):hashlib.sha256(f.read_bytes()).hexdigest() for f in sources}
    manifest['kingslayer_attack_edit']={'kind':'imagegen_character_identity_and_continuous_attack_repair',
        'input':'art_source/sources/kingslayer_attack_source.png',
        'output':'art_source/generated/squad/kingslayer_attack.png',
        'layout':'4 rows x 8 columns: down, up, left, right; animated arms and blades retained; no added effects',
        'neutral_endpoints':[0,7],'neutral_source':'matching directional idle',
        'legacy_roll_source_rows':[4,6,7,5],
        'identity_reference':'art_source/generated/squad/kingslayer_walk.png',
        'prompt':'Match the reviewed walking character hood, hair, mask and detailed costume; four rows down/up/left/right, eight continuous dagger slash poses, neutral/windup/drawback/impact/extension/followthrough/retract/neutral; preserve animated shoulders/arms/weapon, short dagger only, no trails, fixed foot baseline and genuine transparent gutters.'}
    manifest['walk_edit']={'kind':'imagegen_leg_cycle_repair','frames':8,
        'leg_opening_degrees':[0,22,45,22,0,22,45,22],
        'alternating_feet':True,'passing_frames':[0,4],
        'w_rows':['up','down','left','right'],'kingslayer_rows':['down','up','left','right']}
    manifest['standing_edit']={'source':'art_source/generated/squad/standing.png','layout':[4,2],
        'roles':['w','kingslayer'],'directions':['down','up','right','left'],'pose':'balanced feet slightly apart',
        'walk_speed_multiplier':1.5}
    manifest['upper_body_stabilization']={'method':'directional master pixels shared by eight walking frames and idle',
        'direction_body_height_px':64,'w_split_y':80,'kingslayer_split_y':78,
        'walk_fps':13.5,'sprint_fps':21.0,'source_images_preserved':True,
        'reason':'remove independently redrawn face/costume and foot-centroid lateral jitter; preserve leg cycle'}
    manifest['skull_coat_repair']={'method':'source-palette coat panels behind existing alpha',
        'reference':'art_source/sources/reunion_source.png','standing_frames':[0,1,2],
        'preserved':'hood, face, mask, hands, feet, death pose and source originals'}
    (SRC/'squad_assets.json').write_text(json.dumps(manifest,indent=2),encoding='utf-8')
    print('SQUAD_ASSETS_PACKED_64PX')

if __name__=='__main__':main()
