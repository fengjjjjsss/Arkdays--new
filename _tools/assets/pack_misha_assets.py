"""Pack Misha's chibi sheets into one 128px-cell atlas and SpriteFrames.

Sources are upscaled opaque sheets on white: flood the background away, median-sample
every frame to one body height, then share a directional head/scarf master across the
walk. Side legs are rebuilt, because the generated steps never read as two legs crossing.
Previews live outside the project.
"""
from pathlib import Path
import argparse, hashlib, json
import numpy as np
from PIL import Image, ImageDraw
ROOT=Path(__file__).resolve().parents[2]
SRC=ROOT/'art_source/generated/floor5/misha'
OUT=ROOT.parent/'_artifacts/misha_art'
TEXTURE='resources/texture/squad/misha.png'
FRAMES='resources/animation/squad/misha_frames.tres'
CELL=128
BODY=58 # W is 64; the same display scale leaves her slightly smaller.
FOOT=(64,96)
SPLIT=78 # Rows above share the directional master; arms below keep their swing.
LEG_TOP=87 # Side rows below this are redrawn.
PALETTE=96
EYE_COLORS=6
EYE_RED=.65
AIM_CUT=(40,44) # Launcher torso runs long against the walk sheets.
RESCUE_CUTS=[(38,44),(36,42)] # Kneeling must sit lower than standing, head size unchanged.
# One stride: passing, opening, contact, closing, then the other leg leads.
STRIDE=[0,3,6,3,0,-3,-6,-3]
LIFT=[3,2,0,0,0,0,0,2]
BOB=[0,0,1,0,0,0,1,0]
SKIN,SOCK,SHOE,LINE=(241,214,200),(236,232,228),(96,28,32),(26,20,24)

def foreground(rgb):
    """Everything not connected to the sheet border through near-white pixels."""
    white=rgb.min(2)>=205;reach=np.zeros_like(white)
    reach[0,:]=reach[-1,:]=True;reach[:,0]=reach[:,-1]=True;reach&=white
    while True:
        grown=reach.copy()
        grown[1:]|=reach[:-1];grown[:-1]|=reach[1:];grown[:,1:]|=reach[:,:-1];grown[:,:-1]|=reach[:,1:]
        grown&=white
        if (grown==reach).all():return ~reach
        reach=grown

def runs(mask,gap=8):
    out=[];start=None;last=None
    for i,live in enumerate(mask):
        if live:
            if start is None:start=i
            last=i
        elif start is not None and i-last>gap:
            out.append((start,last+1));start=None
    if start is not None:out.append((start,last+1))
    return out

def sheet(name,counts):
    rgb=np.array(Image.open(SRC/f'{name}.png').convert('RGB'));live=foreground(rgb);rows=[]
    bands=runs(live.sum(1)>0)
    if len(bands)!=len(counts):raise ValueError(f'{name}: rows {bands}')
    for (top,bottom),count in zip(bands,counts):
        spans=runs(live[top:bottom].sum(0)>0)
        if len(spans)!=count:raise ValueError(f'{name}: columns {spans}')
        row=[]
        for left,right in spans:
            ys=np.nonzero(live[top:bottom,left:right].sum(1))[0]
            box=(slice(top+ys[0],top+ys[-1]+1),slice(left,right))
            row.append((rgb[box],live[box]))
        rows.append(row)
    return rows

def shrink(frame,scale):
    """Median per output texel keeps flat clusters; half coverage decides the outline."""
    rgb,live=frame
    h=max(1,round(rgb.shape[0]*scale));w=max(1,round(rgb.shape[1]*scale))
    out=np.zeros((h,w,4),dtype=np.uint8)
    ys=np.linspace(0,rgb.shape[0],h+1).astype(int);xs=np.linspace(0,rgb.shape[1],w+1).astype(int)
    for y in range(h):
        for x in range(w):
            mask=live[ys[y]:ys[y+1],xs[x]:xs[x+1]]
            if mask.mean()>=.5:
                out[y,x,:3]=np.median(rgb[ys[y]:ys[y+1],xs[x]:xs[x+1]][mask],axis=0);out[y,x,3]=255
    return out

def row_scale(row,height=BODY):
    return height/max(f[0].shape[0] for f in row)

def cut(tile,span):
    return np.delete(tile,range(*span),axis=0)

def head_center(tile):
    cols=np.nonzero(tile[:tile.shape[0]*6//10,:,3].sum(0))[0]
    return (cols[0]+cols[-1])/2

def place(tile,center):
    """Bottom on the foot line, head column on the given cell x."""
    cell=np.zeros((CELL,CELL,4),dtype=np.uint8)
    left=round(center-head_center(tile));top=FOOT[1]-tile.shape[0]
    if left<0 or top<0 or left+tile.shape[1]>CELL:raise ValueError('Clipped frame')
    cell[top:FOOT[1],left:left+tile.shape[1]]=tile
    return cell

def side_legs(cell,facing,step):
    """Far leg shaded behind the near leg, so the pass is visible at game size."""
    bob=BOB[step];body=cell.copy();body[LEG_TOP:]=0
    if bob:
        body[1:]=body[:-1].copy();body[0]=0
    layer=Image.new('RGBA',(CELL,CELL));draw=ImageDraw.Draw(layer)
    hip=FOOT[0]-facing
    for near,reach,lift in [(False,-STRIDE[step],LIFT[(step+4)%8]),(True,STRIDE[step],LIFT[step])]:
        shade=1. if near else .62
        tone=lambda color:tuple(round(c*shade) for c in color)+(255,)
        x=hip+(2 if near else -2)*-facing;foot=FOOT[0]+reach*facing+(1 if near else -1)*-facing
        y=FOOT[1]-1-lift;top=LEG_TOP-2
        draw.line([(x,top),(foot,y-2)],fill=LINE+(255,),width=5)
        draw.rectangle([foot-3,y-2,foot+3,y],fill=LINE+(255,))
        draw.line([(x,top),(foot,y-3)],fill=tone(SKIN),width=3)
        band=top+(y-2-top)*6//10
        draw.line([(x+(foot-x)*.5-1,band),(x+(foot-x)*.5+1,band)],fill=tone(SOCK),width=2)
        draw.rectangle([foot-2,y-2,foot+2,y-1],fill=tone(SHOE))
    legs=np.array(layer);torso=body[:,:,3]>0
    legs[torso]=body[torso]
    return legs

def walk(row,master_index,facing=0):
    """Share the head and scarf; side rows also get rebuilt legs."""
    scale=row_scale(row);tiles=[shrink(f,scale) for f in row];master=place(tiles[master_index],FOOT[0])
    frames=[]
    for step,tile in enumerate(tiles):
        cell=place(tile,FOOT[0]);cell[:SPLIT]=master[:SPLIT]
        frames.append(side_legs(cell,facing,step) if facing else cell)
    return frames,master

def teal(rgb):
    r,g,b=[rgb[...,i].astype(int) for i in range(3)]
    return (g-r>=12)&(b-r>=12)

def palette_of(colors,count):
    return Image.fromarray(colors.reshape(1,-1,3)).quantize(colors=count,dither=Image.Dither.NONE)

def atlas_image(cells):
    """Eyes get their own small palette: they are too few pixels to survive a shared one."""
    live=np.concatenate([c[c[:,:,3]>0][:,:3] for c in cells]);eyes=teal(live)
    body=palette_of(live[~eyes],PALETTE-EYE_COLORS);eye=palette_of(live[eyes],EYE_COLORS)
    rows=(len(cells)+7)//8;atlas=Image.new('RGBA',(CELL*8,CELL*rows))
    for i,c in enumerate(cells):
        tile=Image.fromarray(c).convert('RGB')
        flat=np.array(tile.quantize(palette=body,dither=Image.Dither.NONE).convert('RGB'))
        tinted=np.array(tile.quantize(palette=eye,dither=Image.Dither.NONE).convert('RGB'))
        mask=teal(c[:,:,:3]);flat[mask]=tinted[mask]
        flat[mask,0]=flat[mask,0]*EYE_RED # Sampling greys them; the reference eyes are teal.
        atlas.paste(Image.fromarray(np.dstack([flat,c[:,:,3]])),(i%8*CELL,i//8*CELL))
    return atlas

def write_frames(animations):
    lines=['[gd_resource type="SpriteFrames" format=3]','',f'[ext_resource type="Texture2D" path="res://{TEXTURE}" id="1"]']
    for i in sorted(set(i for ids,_,_ in animations.values() for i in ids)):
        lines+=['',f'[sub_resource type="AtlasTexture" id="f{i}"]','atlas = ExtResource("1")',f'region = Rect2({i%8*CELL}, {i//8*CELL}, {CELL}, {CELL})']
    entries=[]
    for action,(ids,speed,loop) in animations.items():
        frames=', '.join('{"duration": 1.0, "texture": SubResource("f%d")}'%i for i in ids)
        entries.append('{"frames": [%s], "loop": %s, "name": &"%s", "speed": %s}'%(frames,str(loop).lower(),action,speed))
    lines+=['','[resource]','animations = [',',\n'.join(entries),']','']
    (ROOT/FRAMES).write_text('\n'.join(lines),encoding='utf-8',newline='\n')

def review(atlas,animations):
    OUT.mkdir(parents=True,exist_ok=True)
    flat=Image.new('RGB',atlas.size,'#26303b');flat.paste(atlas,(0,0),atlas)
    flat.crop((0,0,CELL*8,atlas.height)).save(OUT/'misha_review.png')
    w=Image.open(ROOT/'resources/texture/squad/w.png').convert('RGBA')
    views=[]
    for step in range(8):
        view=Image.new('RGB',(CELL*7,CELL),'#3a3f3a')
        order=[('walk_down',step),('walk_up',step),('walk_left',step),('walk_right',step),('aim',step%3),('rescue',step//2%2),('dragged',step//2%2)]
        for x,(action,frame) in enumerate(order):
            i=animations[action][0][frame];tile=atlas.crop((i%8*CELL,i//8*CELL,(i%8+1)*CELL,(i//8+1)*CELL));view.paste(tile,(x*CELL,0),tile)
        views.append(view.crop((0,20,view.width,110)).resize((view.width*2,180),Image.Resampling.NEAREST))
    views[0].save(OUT/'misha_actions.gif',save_all=True,append_images=views[1:],duration=74,loop=0)
    # Same display scale as the squad: W beside her at 1x, then 4x nearest.
    strip=Image.new('RGBA',(CELL*5,CELL),(58,63,58,255))
    strip.alpha_composite(w.crop((0,5*CELL,CELL,6*CELL)),(0,0))
    for x,i in enumerate([animations['walk_right'][0][k] for k in [0,2,4,6]]):
        tile=atlas.crop((i%8*CELL,i//8*CELL,(i%8+1)*CELL,(i//8+1)*CELL));strip.alpha_composite(tile,((x+1)*CELL,0))
    small=strip.resize((round(strip.width*.365625),round(strip.height*.365625)),Image.Resampling.NEAREST)
    small.resize((small.width*4,small.height*4),Image.Resampling.NEAREST).save(OUT/'misha_game_scale.png')

def main():
    argparse.ArgumentParser(description=__doc__).parse_args()
    side=sheet('walk_side_pixel',[8,8]);depth=sheet('walk_front_back_pixel',[8,8])
    aim=sheet('launcher_empty_pixel',[3])[0];rescue=sheet('rescue_pixel',[2])[0];dragged=sheet('dragged_pixel',[2])[0]
    down,idle_down=walk(depth[0],0);up,idle_up=walk(depth[1],0)
    left,idle_left=walk(side[0],7,-1);right,idle_right=walk(side[1],7,1)
    aim_scale=row_scale(aim,BODY+AIM_CUT[1]-AIM_CUT[0])
    aim_cells=[place(cut(shrink(f,aim_scale),AIM_CUT),FOOT[0]-3) for f in aim]
    rescue_scale=row_scale(rescue);rescue_cells=[place(cut(shrink(f,rescue_scale),span),FOOT[0]-3) for f,span in zip(rescue,RESCUE_CUTS)]
    dragged_scale=row_scale(dragged);dragged_cells=[place(shrink(f,dragged_scale),FOOT[0]-3) for f in dragged]
    blank=np.zeros((CELL,CELL,4),dtype=np.uint8)
    cells=down+up+left+right+[idle_down,idle_up,idle_left,idle_right]+aim_cells+[blank]+rescue_cells+dragged_cells+[blank]*4
    atlas=atlas_image(cells);(ROOT/TEXTURE).parent.mkdir(parents=True,exist_ok=True);atlas.save(ROOT/TEXTURE,optimize=True)
    animations={}
    for y,d in enumerate(['down','up','left','right']):
        animations[f'walk_{d}']=(list(range(y*8,y*8+8)),13.5,True);animations[f'idle_{d}']=([32+y],1.,False)
    animations.update(aim=([36,37,38],8.,False),rescue=([40,41],3.,True),dragged=([42,43],5.,True))
    write_frames(animations);review(atlas,animations)
    sources=['standing_pixel.png','walk_side_pixel.png','walk_front_back_pixel.png','launcher_empty_pixel.png','rescue_pixel.png','dragged_pixel.png']
    manifest={'cell_px':CELL,'body_height_px':BODY,'foot_anchor_px':list(FOOT),'palette_limit':PALETTE,
        'derived':{'side_legs':'rebuilt from STRIDE/LIFT, far leg shaded; source steps unreadable',
            'upper_body':'head and scarf shared per direction from one master frame',
            'standing':'identity reference only; its side faces do not match the walk sheets',
            'left_actions':'aim, rescue and dragged are authored facing right and flipped at runtime'},
        'texture_sha256':hashlib.sha256((ROOT/TEXTURE).read_bytes()).hexdigest(),
        'sources':{n:hashlib.sha256((SRC/n).read_bytes()).hexdigest() for n in sources},
        'actions':{a:{'frames':len(v[0]),'speed_fps':v[1],'loop':v[2]} for a,v in animations.items()}}
    (SRC/'pack_manifest.json').write_text(json.dumps(manifest,indent=2)+'\n',encoding='utf-8',newline='\n')
    print('MISHA_ASSETS_PACKED')

if __name__=='__main__':main()
