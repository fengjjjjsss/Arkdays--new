"""Pack the two approved Floor 4 boss sheets and their directional attacks.

First use: --chen <png> --hoshiguma <png>. Originals are preserved byte-for-byte.
Subsequent runs rebuild from canonical art_source files. Default runs require
all four ImageGen front/back attack sheets; their 4x2 layout is verified before
ingestion. --source-only is an explicit diagnostic rebuild without those actions.
"""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
import numpy as np
from PIL import Image,ImageDraw,ImageOps
from pack_floor4_enemies import side_walk_sheet

ROOT=Path(__file__).resolve().parents[2]
SOURCE=ROOT/'art_source/references/floor4/bosses'
GENERATED=ROOT/'art_source/generated/floor4/bosses'
TEXTURE=ROOT/'resources/texture/floor4/bosses'
ANIMATION=ROOT/'resources/animation/floor4'
OUTPUT=ROOT.parent/'_artifacts/floor4_bosses'
# 4 texels per world px: the reviewed 256px layout (shown at 0.457) scaled to a 468px cell
# shown at 0.25. Coordinates reviewed on the 256px cells below go through k().
HD=468/256
BODY=117
FRAME=468
ANCHOR=(FRAME//2,FRAME//2+BODY//2)
PALETTE=96
PREVIEW_SCALE=2


def k(value):
    """A coordinate reviewed on the 256px cell, in the current cell."""
    return round(value*HD)


def rects(xs,top,bottom):
    return [(xs[i],top,xs[i+1],bottom) for i in range(len(xs)-1)]


def source_boxes(name):
    if name=='boss_chen':
        return {'move_front':rects([75,245,402,561,720,878,1037,1198,1396],0,183),
            'move_back':rects([93,266,423,582,743,903,1062,1223,1394],185,367),
            'move_front_left':rects([70,249,418,585,747,903,1063,1226,1406],368,550),
            'move_left':rects([72,250,416,577,739,904,1067,1226,1407],550,730),
            'attack_right':rects([0,163,334,531,728,927,1088,1280,1448],730,925),
            'down':rects([224,404,608,877,1222],930,1086)}
    return {'move_front':rects([20,198,376,555,732,899,1072,1242,1437],0,194),
        'move_back':rects([28,213,382,558,737,907,1078,1256,1448],194,393),
        'move_left':rects([20,195,357,529,705,873,1044,1220,1410],393,573),
        'move_right':rects([7,188,348,521,695,874,1051,1230,1419],573,750),
        'attack_right':rects([0,158,343,535,732,939,1089,1247,1448],750,943),
        'down':rects([258,437,637,867,1141],943,1086)}


def binary(image):
    data=np.array(image.convert('RGBA'))
    data[:,:,3]=np.where(data[:,:,3]>=128,255,0)
    data[data[:,:,3]==0,:3]=0
    return Image.fromarray(data)


def clean_original_attack(name, original, boxes):
    """Reviewed masks separate overlapping neighboring boots from real effects.

    Coordinates refer to immutable 1448x1086 originals. Bright attack geometry
    crossing a nominal cell is retained; only visually identified neighboring
    body/weapon areas are removed before mirroring.
    """
    crops=list(boxes); masks={}
    if name=='boss_chen':
        crops[2]=(334,730,550,925)
        crops[4]=(700,730,939,925)
        crops[5]=(850,730,1088,925)
    else:
        crops[2]=(343,750,555,943)
        crops[3]=(520,750,755,943)
        crops[4]=(695,750,939,943)
    result=[]
    for index,box in enumerate(crops):
        frame=np.array(binary(original.crop(box)))
        yy,xx=np.indices(frame.shape[:2]);xx+=box[0];yy+=box[1]
        rgb=frame[:,:,:3].astype('int16')
        red=(rgb[:,:,0]>70)&(rgb[:,:,0]>rgb[:,:,1]*1.5)&(rgb[:,:,0]>rgb[:,:,2]*1.3)
        cyan=(rgb[:,:,1]>20)&(rgb[:,:,2]>20)&(rgb[:,:,1]>rgb[:,:,0]+3)&(rgb[:,:,2]>rgb[:,:,0]+3)
        remove=np.zeros(frame.shape[:2],dtype=bool)
        if name=='boss_chen':
            if index==2:remove=(xx>=500)&~(red&(yy>=820)&(yy<880))
            if index==3:remove=(xx>=680)&~((red|(rgb.mean(2)>150))&(yy<875))
            if index==4:remove=((xx<728)&(yy<860))|((xx>=850)&(yy<790))|((xx>=880)&~(red&(yy>=815)&(yy<880)))
            if index==5:remove=((xx<927)&~((red&(yy<810))|((xx>=908)&(yy>=850)&(rgb.mean(2)<100))))|((xx<927)&red&(yy>=810))
        else:
            if index==2:remove=(xx>=515)&~cyan
            if index==3:remove=((xx<558)&(cyan|(rgb.mean(2)>150)))|((xx>=700)&~(cyan|(rgb.mean(2)>150)))
            if index==4:remove=((xx<755)&(cyan|(rgb.mean(2)>150)))|((xx>=915)&~(cyan|(rgb.mean(2)>150)))
        frame[remove]=0
        masks[index]={'rule':'reviewed body/effect ownership mask','removed_opaque_pixels':int(((np.array(binary(original.crop(box)))[:,:,3]>0)&remove).sum())}
        result.append(Image.fromarray(frame))
    return result,crops,masks


def anchor(image):
    """Place feet from dense dark body pixels, excluding bright red/cyan attacks."""
    data=np.array(image).astype('int16');rgb=data[:,:,:3]
    red=(rgb[:,:,0]>70)&(rgb[:,:,0]>rgb[:,:,1]*1.5)&(rgb[:,:,0]>rgb[:,:,2]*1.3)
    cyan=(rgb[:,:,1]>50)&(rgb[:,:,2]>50)&(rgb[:,:,1]>rgb[:,:,0]*1.4)&(rgb[:,:,2]>rgb[:,:,0]*1.4)
    dark=(data[:,:,3]>0)&(rgb.mean(2)<120)&~red&~cyan
    rows=dark.sum(1);valid=np.flatnonzero(rows>max(3,rows.max()*.12))
    if not len(valid):raise ValueError('No identifiable body in frame')
    foot=int(valid[-1]+1);lower=dark[max(0,foot-round(image.height*.28)):foot];weights=lower.sum(0)
    center=float((np.arange(image.width)*weights).sum()/max(1,weights.sum()))
    return center,foot


def directional_sheet(path):
    image=Image.open(path).convert('RGBA')
    if (np.array(image)[:,:,3]<128).mean()<.25:
        raise ValueError('Directional attack lacks transparent backdrop: '+str(path))
    frames=[]; boxes=[]
    for row in range(2):
        top,bottom=round(image.height*row/2),round(image.height*(row+1)/2)
        occupied=np.array(image.crop((0,top,image.width,bottom)))[:,:,3]>=128
        weights=occupied.sum(0)
        cuts=[0]
        for col in range(1,4):
            nominal=round(image.width*col/4)
            candidates=[x for x in range(max(cuts[-1]+20,nominal-image.width//12),min(image.width-1,nominal+image.width//12)) if weights[x]==0]
            if not candidates:
                raise ValueError('No transparent separator for generated row %d column %d: %s'%(row,col,path))
            cuts.append(min(candidates,key=lambda x:abs(x-nominal)))
        cuts.append(image.width)
        for col in range(4):
            box=(cuts[col],top,cuts[col+1],bottom)
            frame=binary(image.crop(box))
            if frame.getbbox() is None: raise ValueError('Empty generated action cell '+str(box))
            frames.append(frame);boxes.append(box)
    return frames,boxes


def sprite_resource(name,actions,size):
    lines=['[gd_resource type="SpriteFrames" load_steps=%d format=3]'%(1+len(actions)+sum(map(len,actions.values()))),'']
    for action in actions:
        lines.append('[ext_resource type="Texture2D" path="res://resources/texture/floor4/bosses/%s_%s.png" id="%s"]'%(name,action,action))
    for action,frames in actions.items():
        for i in range(len(frames)):
            lines+=['','[sub_resource type="AtlasTexture" id="%s_%d"]'%(action,i),
                'atlas = ExtResource("%s")'%action,'region = Rect2(%d, 0, %d, %d)'%(i*size,size,size)]
    entries=[]
    for action,frames in actions.items():
        entries.append('{"frames": [%s], "loop": %s, "name": &"%s", "speed": 10.0}'%(
            ', '.join('{"duration": 1.0, "texture": SubResource("%s_%d")}'%(action,i) for i in range(len(frames))),
            'true' if action.startswith('move') else 'false',action))
    lines+=['','[resource]','animations = [',',\n'.join(entries),']','']
    (ANIMATION/(name+'_frames.tres')).write_text('\n'.join(lines),encoding='utf-8')


def repair_chen_front(sheet):
    """Remove the extra right ponytail in four authored downward attack cells.

    Masks are reviewed final-frame coordinates: keep the left ponytail, bob,
    hands, blade and red slash pixels. The immutable source stays untouched.
    """
    masks = {
        2: [(139,128),(146,128),(160,136),(160,148),(145,148),(145,140),(139,136)],
        4: [(145,133),(166,133),(166,151),(151,151),(150,144),(144,141)],
        5: [(144,129),(166,129),(166,147),(144,147)],
        6: [(147,128),(166,128),(166,146),(147,146)],
    }
    pixels=np.array(sheet)
    for index,polygon in masks.items():
        mask=Image.new('1',(FRAME,FRAME));ImageDraw.Draw(mask).polygon([(k(x),k(y)) for x,y in polygon],fill=1)
        frame=pixels[:,index*FRAME:(index+1)*FRAME]
        rgb=frame[:,:,:3].astype('int16')
        # Bright red/white effects crossing the tail are still authored attacks.
        attack=((rgb[:,:,0]>70)&(rgb[:,:,0]>rgb[:,:,2]*1.5)&(rgb[:,:,0]>rgb[:,:,1]*1.5))|(rgb.mean(2)>190)
        yy,xx=np.indices(frame.shape[:2])
        blue_hair=(rgb[:,:,2]>=rgb[:,:,0]+12)&(rgb[:,:,2]>=rgb[:,:,1]+12)
        # Restore neutral clothing/black glove pixels at the silhouette boundary;
        # only blue hair may be cut where a tail root approaches the body.
        body_right=k({2:143,4:142,5:145,6:146}[index])
        body=(xx<=body_right)&~blue_hair
        skin=(rgb[:,:,0]>65)&(rgb[:,:,0]>rgb[:,:,2]+8)&(rgb[:,:,0]>rgb[:,:,1]+5)
        frame[np.array(mask)&~attack&~body&~skin]=0
    alive=pixels[:,:,3]>0; padded=np.pad(alive,1); neighbors=np.zeros_like(alive,dtype='uint8')
    for dy in range(3):
        for dx in range(3):
            if (dx,dy)!=(1,1):neighbors+=padded[dy:dy+alive.shape[0],dx:dx+alive.shape[1]]
    pixels[alive&(neighbors==0)]=0
    return Image.fromarray(pixels)


def _chen_class(p):
    r,g,b,a=p
    if a<128: return '.'
    if r>150 and g>110: return 's'
    if r>120 and r>b+40: return 'R'
    if b>r+15 and b>60: return 'h'
    if r+g+b<120: return 'k'
    if r>b: return 'e'
    return 'x'


def trim_chen_right_loop(sheet):
    """Second pass: every downward attack cell still had a hair loop past the right ear
    (read as a twin tail), and cell 6 lost its left ponytail.

    Rows between the ear and the chin drop navy hair/outline pixels right of the ear
    column (slash-adjacent dark reds kept), the new edge gets a 1px outline; cell 6
    borrows cell 7's left tail (head 1px lower) into transparent pixels only.
    Skin, eye/ear and red slash classes are asserted unchanged.
    """
    before=sheet.copy(); im=sheet.copy(); outline=(31,27,52,255)
    for f in range(8):
        ox=f*FRAME; px=lambda x,y: im.getpixel((ox+x,y))
        top=next(y for y in range(FRAME) if any(_chen_class(px(x,y))=='h' for x in range(FRAME)))
        ear_right=max(x for y in range(top-k(3),top+k(14)) for x in range(k(128),k(200)) if _chen_class(px(x,y)) in 'ke')
        chin=max(y for y in range(top,top+k(45)) for x in range(k(110),k(150)) if _chen_class(px(x,y))=='s')
        for y in range(top+k(8),chin+k(3)):
            removed=False
            for x in range(ear_right+1,k(200)):
                p=px(x,y); c=_chen_class(p)
                near_slash=any(_chen_class(px(x+dx,y+dy))=='R' for dx,dy in ((1,0),(-1,0),(0,1),(0,-1)))
                if c in 'hkx' and (p[2]>=p[0] or not near_slash):
                    im.putpixel((ox+x,y),(0,0,0,0)); removed=True
            if removed:
                for x in range(ear_right,k(100),-1):
                    c=_chen_class(px(x,y))
                    if c=='.': continue
                    if c=='h': im.putpixel((ox+x,y),outline)
                    break
    for y in range(k(124),k(146)):
        for x in range(k(94),k(116)):
            src=before.getpixel((7*FRAME+x,y))
            if _chen_class(src) in 'hkx' and im.getpixel((6*FRAME+x,y-k(1)))[3]<128:
                im.putpixel((6*FRAME+x,y-k(1)),src)
    for y in range(FRAME):
        for x in range(sheet.width):
            if _chen_class(before.getpixel((x,y))) in 'sRe':
                assert before.getpixel((x,y))==im.getpixel((x,y)),('protected pixel changed',x,y)
    return im


def pack(name,source_only=False):
    source=SOURCE/(name+'.png')
    original=Image.open(source).convert('RGBA')
    if original.size!=(1448,1086): raise ValueError('Approved source dimensions changed: '+name)
    pixels=np.array(original)
    assert (pixels[:,:,3]==0).any(), 'No true source transparency'
    boxes=source_boxes(name)
    actions={action:[binary(original.crop(box)) for box in crops] for action,crops in boxes.items()}
    provenance={action:{'kind':'source','source':str(source.relative_to(ROOT)).replace('\\','/'),'crops':crops} for action,crops in boxes.items()}
    actions['attack_right'],attack_crops,attack_masks=clean_original_attack(name,original,boxes['attack_right'])
    provenance['attack_right']['crops']=attack_crops
    provenance['attack_right']['neighbor_masks_source_px']=attack_masks
    repaired_actions=[]
    if not source_only:
        walking=GENERATED/(name+'_move_side.png')
        rows=side_walk_sheet(walking,2)
        repaired_actions=['move_front_left','move_left'] if name=='boss_chen' else ['move_left','move_right']
        for row,action in enumerate(repaired_actions):
            actions[action]=rows[row]
            provenance[action]={'kind':'generated_leg_anatomy_repair','source':str(walking.relative_to(ROOT)).replace('\\','/'),
                'source_sha256':hashlib.sha256(walking.read_bytes()).hexdigest(),'grid':[8,2],'row':row,
                'method':'eight-frame side-walk: passing boots at frames 1/5, opposite spread contacts at 3/7'}
    actions['attack_left']=[ImageOps.mirror(frame) for frame in actions['attack_right']]
    provenance['attack_left']={'kind':'horizontal_mirror','of':'attack_right'}
    if name=='boss_chen':
        actions['move_right']=[ImageOps.mirror(frame) for frame in actions['move_left']]
        provenance['move_right']={'kind':'horizontal_mirror','of':'move_left'}
    scales={action:BODY/(actions['move_front'][0].getbbox()[3]-actions['move_front'][0].getbbox()[1]) for action in actions}
    for action in repaired_actions:
        first=actions[action][0]; _,foot=anchor(first)
        scales[action]=BODY/(foot-first.getbbox()[1])
    if name=='boss_chen' and 'move_left' in repaired_actions: scales['move_right']=scales['move_left']
    for action in ('attack_front','attack_back'):
        target=GENERATED/(name+'_'+action+'.png')
        if source_only:continue
        if not target.exists():raise FileNotFoundError(target)
        frames,crops=directional_sheet(target)
        actions[action]=frames
        # Frame 1 is an authored standing windup; preserve its body scale throughout.
        first=frames[0].getbbox()
        _,foot=anchor(frames[0])
        scales[action]=BODY/(foot-first[1])
        provenance[action]={'kind':'generated_directional_animation','source':str(target.relative_to(ROOT)).replace('\\','/'),
            'source_sha256':hashlib.sha256(target.read_bytes()).hexdigest(),'crops':crops}
    size=FRAME;feet=ANCHOR
    # Lock a single 96-color palette from opaque source pixels before any resizing.
    colors=np.concatenate([np.array(frame)[np.array(frame)[:,:,3]>0,:3] for frames in actions.values() for frame in frames])
    palette=Image.fromarray(colors.reshape(1,-1,3)).quantize(colors=PALETTE,method=Image.Quantize.MEDIANCUT,dither=Image.Dither.NONE)
    result={'source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),'source_px':list(original.size),
        'source_alpha':{'transparent':int((pixels[:,:,3]==0).sum()),'partial':int(((pixels[:,:,3]>0)&(pixels[:,:,3]<255)).sum())},
        'frame_px':[size,size],'foot_anchor_px':list(feet),'body_height_px':BODY,'palette_limit':PALETTE,'actions':{}}
    for action,frames in actions.items():
        sheet=Image.new('RGBA',(size*len(frames),size))
        for i,frame in enumerate(frames):
            scale=scales[action]; cx,foot=anchor(frame)
            resized=frame.resize((max(1,round(frame.width*scale)),max(1,round(frame.height*scale))),Image.Resampling.NEAREST)
            rgba=resized.convert('RGB').quantize(palette=palette,dither=Image.Dither.NONE).convert('RGBA')
            rgba.putalpha(resized.getchannel('A'))
            left=round(feet[0]-cx*scale);top=round(feet[1]-foot*scale);bbox=rgba.getbbox()
            if not (0<=left+bbox[0]<left+bbox[2]<=size and 0<=top+bbox[1]<top+bbox[3]<=size):
                raise ValueError('Clipped '+name+'/'+action+'/'+str(i))
            sheet.alpha_composite(rgba,(i*size+left,top))
        data=np.array(sheet);alive=data[:,:,3]>0;padded=np.pad(alive,1);neighbors=np.zeros_like(alive,dtype='uint8')
        for dy in range(3):
            for dx in range(3):
                if (dx,dy)!=(1,1):neighbors+=padded[dy:dy+alive.shape[0],dx:dx+alive.shape[1]]
        data[alive&(neighbors==0)]=0;data[data[:,:,3]==0,:3]=0;sheet=Image.fromarray(data)
        if name=='boss_chen' and action=='attack_front':
            sheet=trim_chen_right_loop(repair_chen_front(sheet))
            provenance[action]['anatomy_repair']='single left ponytail; reviewed right-tail masks, right-ear hair loop trim, cell 6 left tail from cell 7'
        destination=TEXTURE/(name+'_'+action+'.png');sheet.save(destination,optimize=True)
        result['actions'][action]={'frames':len(frames),'scale':scales[action],'provenance':provenance[action],
            'bounds':[list(sheet.crop((i*size,0,(i+1)*size,size)).getbbox()) for i in range(len(frames))],
            'sha256':hashlib.sha256(destination.read_bytes()).hexdigest()}
    sprite_resource(name,actions,size)
    result['availability']={'attack':{direction:('available' if 'attack_'+direction in actions else 'missing') for direction in ('front','back','left','right')},
        'diagonal_attack':'missing','chen_original_right_walk':False if name=='boss_chen' else None}
    return result


def preview(assets):
    rows=[]
    for name,asset in assets.items():
        for action in asset['actions']:
            rows.append((name+'/'+action,Image.open(TEXTURE/(name+'_'+action+'.png')).convert('RGBA')))
    cell=FRAME*PREVIEW_SCALE
    width=cell*8+20;row_height=(cell+10)*2+30
    board=Image.new('RGBA',(width,len(rows)*row_height),(34,38,48,255));draw=ImageDraw.Draw(board)
    for row,(label,sheet) in enumerate(rows):
        y=row*row_height;draw.text((8,y+4),label+' / dark and bright / %dx nearest'%PREVIEW_SCALE,fill='white')
        for v,bg in enumerate([(34,38,48,255),(213,214,204,255)]):
            top=y+25+v*(cell+10);draw.rectangle((0,top,width,top+cell+9),fill=bg)
            board.alpha_composite(sheet.resize((sheet.width*PREVIEW_SCALE,sheet.height*PREVIEW_SCALE),Image.Resampling.NEAREST),(8,top))
    board.convert('RGB').save(OUTPUT/'contact_sheet.jpg',quality=95)
    for name,asset in assets.items():
        directions=['front','back','left','right']
        if not all('attack_'+direction in asset['actions'] for direction in directions):continue
        sheets=[Image.open(TEXTURE/(name+'_attack_'+direction+'.png')).convert('RGBA') for direction in directions]
        review=Image.new('RGBA',(cell*4+20,(cell+30)*4),(34,38,48,255));review_labels=ImageDraw.Draw(review)
        for row,direction in enumerate(directions[:2]):
            for segment in range(2):
                top=(row*2+segment)*(cell+30)
                review_labels.text((8,top+4),name+' / attack_'+direction+' / frames %d-%d / %dx nearest'%(segment*4+1,segment*4+4,PREVIEW_SCALE),fill='white')
                strip=sheets[row].crop((segment*FRAME*4,0,(segment+1)*FRAME*4,FRAME))
                review.alpha_composite(strip.resize((FRAME*4*PREVIEW_SCALE,cell),Image.Resampling.NEAREST),(8,top+25))
        review.convert('RGB').save(OUTPUT/(name.removeprefix('boss_')+'_attack_review.jpg'),quality=95)
        movie=[]
        for index in range(8):
            frame=Image.new('RGBA',((cell+10)*4,cell+60),(50,55,65,255));labels=ImageDraw.Draw(frame)
            for column,(direction,sheet) in enumerate(zip(directions,sheets)):
                labels.text((column*(cell+10)+8,8),direction+' / frame '+str(index+1),fill='white')
                sprite=sheet.crop((index*FRAME,0,(index+1)*FRAME,FRAME)).resize((cell,cell),Image.Resampling.NEAREST)
                frame.alpha_composite(sprite,(column*(cell+10),32))
            movie.append(frame.convert('RGB').quantize(colors=128,dither=Image.Dither.NONE))
        movie[0].save(OUTPUT/(name+'_attacks.gif'),save_all=True,append_images=movie[1:],
            duration=[300,120,120,120,120,120,160,650],loop=0,disposal=2,optimize=False)


def main():
    global OUTPUT
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--chen',type=Path);parser.add_argument('--hoshiguma',type=Path)
    parser.add_argument('--source-only',action='store_true',help='Diagnostic rebuild using only approved original sheets; omits generated front/back attacks')
    parser.add_argument('--only',nargs='+',choices=['boss_chen','boss_hoshiguma'],help='Rebuild selected bosses, preserving other manifest entries')
    parser.add_argument('--preview-dir',type=Path,help='External preview output directory')
    args=parser.parse_args()
    if args.preview_dir: OUTPUT=args.preview_dir
    selected=args.only or ['boss_chen','boss_hoshiguma']
    if not args.source_only:
        required=[GENERATED/(name+'_'+action+'.png') for name in selected for action in ('attack_front','attack_back','move_side')]
        missing=[str(path) for path in required if not path.exists()]
        if missing:raise FileNotFoundError('Required directional sources missing:\n'+'\n'.join(missing))
    for path in (SOURCE,TEXTURE,ANIMATION,OUTPUT):path.mkdir(parents=True,exist_ok=True)
    for name,path in [('boss_chen',args.chen),('boss_hoshiguma',args.hoshiguma)]:
        if path:shutil.copyfile(path,SOURCE/(name+'.png'))
    assets=json.loads((SOURCE/'manifest.json').read_text())['assets'] if args.only else {}
    assets.update({name:pack(name,args.source_only) for name in selected})
    (SOURCE/'manifest.json').write_text(json.dumps({'schema':1,'assets':assets},separators=(',',':'))+'\n',encoding='utf-8')
    preview({name:assets[name] for name in selected})
    for name,asset in assets.items():print('BOSS_PACK_PASS',name,len(asset['actions']),'actions',sum(a['frames'] for a in asset['actions'].values()),'frames')


if __name__=='__main__':main()
