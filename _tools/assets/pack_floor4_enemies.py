"""Extract user-authored Floor 4 reference sheets; no invented animation poses.

python _tools/assets/pack_floor4_enemies.py --source-dir <attachment folder>
Repeat without arguments to rebuild from preserved originals. Outputs use binary
alpha, source-derived palettes, nearest resize and stable feet. Use --generated
after the eight transparent sheets have passed --validate-generated and visual
layout review. The authored JPEGs remain the authoritative crop coordinate space.
Default rebuild uses all eight transparent sheets; --legacy-jpeg is the explicit
opt-in for the earlier threshold backdrop-removal path.
"""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
from collections import deque
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'art_source/references/floor4/enemies'
GENERATED = ROOT / 'art_source/generated/floor4/enemies'
GENERATED_MODE = False
TEXTURE = ROOT / 'resources/texture/floor4/enemies'
ANIMATION = ROOT / 'resources/animation/floor4'
PREVIEW = ROOT.parent / '_artifacts/floor4_enemies'
HELICOPTER_DENSITY = 4
# Sharp sheets: 4 texels per world px. name -> (texel multiplier over the original
# pack = old runtime scale x 4, atlas px, foot offset px below the cell centre).
HD_ASSETS = {'lungmen_police_melee': (3.6, 232, 47), 'lungmen_police_ranged': (3.6, 232, 47),
             'heisuo': (2.6, 416, 52), 'rhodes_reserve_sniper': (1.4625, 376, 47),
             'rhodes_reserve_caster': (1.4625, 376, 47)}
ATLAS = 256 # current Rhodes atlas cell; reviewed hair/face windows below are in 256px space.
HEISUO_WALK = GENERATED / 'heisuo_move_side.png'


def side_walk_sheet(path, rows=1):
    """Read reviewed eight-column isolated walking frames at source resolution."""
    image=Image.open(path).convert('RGBA')
    result=[]
    for row in range(rows):
        frames=[]
        top,bottom=round(image.height*row/rows),round(image.height*(row+1)/rows)
        weights=(np.array(image.crop((0,top,image.width,bottom)))[:,:,3]>=128).sum(0)
        cuts=[0]
        for col in range(1,8):
            nominal=round(image.width*col/8)
            candidates=[x for x in range(max(cuts[-1]+1,nominal-image.width//16),
                                         min(image.width,nominal+image.width//16)) if weights[x]==0]
            if not candidates:raise ValueError('No transparent side-walk separator: '+str(path)+' '+str((row,col)))
            cuts.append(min(candidates,key=lambda x:abs(x-nominal)))
        cuts.append(image.width)
        for col in range(8):
            box=(cuts[col],top,cuts[col+1],bottom)
            data=np.array(image.crop(box))
            data[:,:,3]=np.where(data[:,:,3]>=128,255,0).astype('uint8')
            data[data[:,:,3]==0,:3]=0
            frame=Image.fromarray(data)
            if frame.getbbox() is None: raise ValueError('Empty side-walk frame: '+str(path))
            frames.append(frame)
        result.append(frames)
    return result


def helicopter_frames():
    """Separate eight real connected airframes per row before cropping effects.

    Gun flames and wreck tails overlap nominal x cells. Their distinct alpha
    components stay assigned to their own body rather than the old JPEG grid.
    """
    image=Image.open(GENERATED/'reference_01.png').convert('RGBA')
    actions={};provenance={};body_width=None
    for row,action in enumerate(('idle','attack','move','down')):
        top,bottom=round(image.height*row/4),round(image.height*(row+1)/4)
        data=np.array(image.crop((0,top,image.width,bottom)))
        data[:,:,3]=np.where(data[:,:,3]>=128,255,0).astype('uint8')
        occupied=data[:,:,3]>0;seen=np.zeros_like(occupied);components=[]
        for y,x in zip(*np.nonzero(occupied)):
            if seen[y,x]:continue
            pending=[(int(x),int(y))];seen[y,x]=True;points=[]
            while pending:
                px,py=pending.pop();points.append((px,py))
                for nx,ny in ((px-1,py),(px+1,py),(px,py-1),(px,py+1)):
                    if 0<=nx<occupied.shape[1] and 0<=ny<occupied.shape[0] and occupied[ny,nx] and not seen[ny,nx]:
                        seen[ny,nx]=True;pending.append((nx,ny))
            components.append(np.array(points,dtype='int32'))
        main=sorted([part for part in components if len(part)>4000],key=lambda part:part[:,0].min())
        if len(main)!=8:raise ValueError('Expected eight separate helicopter bodies: '+action)
        if action=='move':body_width=int(main[0][:,0].max()-main[0][:,0].min()+1)
        centers=[float(part[:,0].mean()) for part in main]
        groups=[[part] for part in main]
        for part in components:
            if len(part)>4000 or len(part)<4:continue
            # Small detached blade traces/debris use the nearest real body center.
            index=min(range(8),key=lambda i:abs(float(part[:,0].mean())-centers[i]))
            groups[index].append(part)
        frames=[];crops=[]
        for group in groups:
            points=np.concatenate(group);xs,ys=points[:,0],points[:,1]
            kept=np.zeros_like(data);kept[ys,xs]=data[ys,xs]
            box=(int(xs.min()),int(ys.min()),int(xs.max()+1),int(ys.max()+1))
            frame=Image.fromarray(kept).crop(box)
            frames.append(frame);crops.append([box[0],box[1]+top,box[2],box[3]+top])
        actions[action]=frames;provenance[action]=crops
    return actions,provenance,body_width
def heisuo_clean_actions(actions):
    """Recover complete connected arcs across old cells; exclude adjacent rows."""
    rows=[(6,'slash_side',220,449,None),(7,'move_front',0,133,None),
          (7,'slash_front',133,262,None),(7,'move_back',480,601,None),
          (7,'slash_back',601,712,None),(7,'down_back',780,887,807)]
    for number,action,top,bottom,minimum_y in rows:
        image=Image.open(GENERATED/('reference_%02d.png'%number)).convert('RGBA')
        data=np.array(image.crop((0,top,image.width,bottom)))
        data[:,:,3]=np.where(data[:,:,3]>=128,255,0).astype('uint8')
        live=data[:,:,3]>0;seen=np.zeros_like(live);parts=[]
        for y,x in zip(*np.nonzero(live)):
            if seen[y,x]:continue
            pending=[(int(x),int(y))];seen[y,x]=True;points=[]
            while pending:
                px,py=pending.pop();points.append((px,py))
                for nx,ny in ((px-1,py),(px+1,py),(px,py-1),(px,py+1)):
                    if 0<=nx<live.shape[1] and 0<=ny<live.shape[0] and live[ny,nx] and not seen[ny,nx]:
                        seen[ny,nx]=True;pending.append((nx,ny))
            part=np.array(points,dtype='int32')
            if len(part)>=4 and (minimum_y is None or part[:,1].min()+top>=minimum_y):parts.append(part)
        if minimum_y is None:
            main=sorted(sorted(parts,key=len,reverse=True)[:8],key=lambda a:a[:,0].mean())
            if min(map(len,main))<2000:raise ValueError('Incomplete heisuo source row '+action)
            centers=[float(p[:,0].mean()) for p in main]
            groups=[[p] for p in main]
            main_ids={id(p) for p in main}
            for part in parts:
                if id(part) in main_ids:continue
                groups[min(range(8),key=lambda i:abs(part[:,0].mean()-centers[i]))].append(part)
        else:
            centers=[147,358,568,779,990,1201,1413,1625]
            groups=[[] for _ in range(8)]
            for part in parts:groups[min(range(8),key=lambda i:abs(part[:,0].mean()-centers[i]))].append(part)
        frames=[]
        for group in groups:
            points=np.concatenate(group);xs,ys=points[:,0],points[:,1]
            kept=np.zeros_like(data);kept[ys,xs]=data[ys,xs]
            frames.append(Image.fromarray(kept).crop((int(xs.min()),int(ys.min()),int(xs.max()+1),int(ys.max()+1))))
        actions[action]=frames
    return actions


RHODES_REPAIRED = ('rhodes_reserve_sniper', 'rhodes_reserve_caster')
RHODES_WALK = GENERATED / 'reference_08_walk.png'
HAIR_COLORS = {
    'dark_gray': ((24,25,30),(49,51,59),(87,90,100)),
    'dark_blue': ((17,24,44),(35,51,83),(71,92,125)),
    'pale_yellow': ((104,83,53),(187,163,106),(241,224,169)),
    'pink': ((91,42,64),(162,91,121),(216,151,176)),
    'dark_brown': ((37,25,22),(76,49,39),(120,82,62)),
}
WALK_LEG_RATIO = .65


def primary_body(frame, index):
    """Discard another vehicle's disconnected nose at authored move-cell edges.

    Cropping is still based on the approved sheet coordinates; no body pixels
    are redrawn. Connected wheel, chassis, antenna and dust pixels survive.
    """
    data = np.array(frame)
    # Move-sheet dust joins the next car nose in a few authored cells, so a
    # plain connected-component pass cannot separate them. The current car's
    # upper half gives its genuine rear edge. Beyond it, retain only neutral
    # lower dust pixels; the blue/black next vehicle cannot survive this mask.
    upper = data[:frame.height // 2, :, 3] > 0
    columns = np.nonzero(upper)[1]
    if len(columns):
        # Reviewed source slot four has dust above the half-height line; that
        # dust otherwise makes the adjoining car's roof look like our rear.
        rear = 172 if index == 4 else int(columns.max()) + 1
        rgb = data[:, :, :3].astype(int)
        neutral_dust = (rgb.max(2) - rgb.min(2) <= 40) & (rgb.mean(2) >= 65)
        yy, xx = np.indices(data.shape[:2])
        data[(xx >= rear) & ~((yy >= frame.height // 2) & neutral_dust)] = 0
        data[xx >= rear + 20] = 0
    live = data[:, :, 3] > 0
    seen = np.zeros(live.shape, dtype=bool)
    groups = []
    for y, x in zip(*np.nonzero(live)):
        if seen[y, x]:
            continue
        pending = [(int(x), int(y))]
        seen[y, x] = True
        group = []
        while pending:
            px, py = pending.pop()
            group.append((px, py))
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    nx, ny = px + dx, py + dy
                    if 0 <= nx < frame.width and 0 <= ny < frame.height and live[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        pending.append((nx, ny))
        groups.append(group)
    if not groups:
        raise ValueError('Empty armored-car frame')
    keep = max(groups, key=len)
    result = np.zeros_like(data)
    for x, y in keep:
        result[y, x] = data[y, x]
    return Image.fromarray(result)


def repaired_walk(name, shorten=True):
    """Keep the first repaired upper body; animate only two small-angle legs.

    Source-derived pixels and palette stay unchanged. Passing poses at frames
    zero/four close the original spread stance before opposite contact poses.
    """
    image = Image.open(RHODES_WALK).convert('RGBA')
    row = RHODES_REPAIRED.index(name)
    frames = []
    for index in range(8):
        box = (round(image.width*index/8), round(image.height*row/2),
               round(image.width*(index+1)/8), round(image.height*(row+1)/2))
        data = np.array(image.crop(box))
        data[:,:,3] = np.where(data[:,:,3]>=128,255,0).astype('uint8')
        data[data[:,:,3]==0,:3] = 0
        frames.append(Image.fromarray(data))
    basis = np.array(frames[0])
    hip = 270 if name.endswith('sniper') else 236
    split = 132
    foot = frames[0].getbbox()[3] - 1
    leg_mask = (basis[:,:,3] > 0)
    yy,xx = np.indices(leg_mask.shape)
    leg_mask &= (yy >= hip) & (xx >= 78) & (xx <= 178)
    result = []
    # Fixed feet height and upper body: no breathing-scale or whole-body bob.
    for phase in (0.0, .707, 1.0, .707, 0.0, -.707, -1.0, -.707):
        data = basis.copy()
        data[leg_mask] = 0
        for y,x in zip(*np.nonzero(leg_mask)):
            along = (y-hip)/max(1,foot-hip)
            side = 1 if x < split else -1
            shift = round(side * (14.0 + phase*17.0) * along)
            nx = x + shift
            if 0 <= nx < data.shape[1]: data[y,nx] = basis[y,x]
        frame = Image.fromarray(data)
        if shorten:
            # Compress only below the hip; preserve the original head/body grid.
            # The authored attack hips-to-boots span is about 28 source-equivalent
            # pixels, compared with the supplement's 43/41-pixel standing legs.
            lower = frame.crop((0,hip,frame.width,foot+1))
            lower = lower.resize((frame.width,round(lower.height*WALK_LEG_RATIO)),Image.Resampling.NEAREST)
            shortened = Image.new('RGBA',frame.size)
            shortened.paste(frame.crop((0,0,frame.width,hip)),(0,0))
            shortened.paste(lower,(0,hip))
            frame = shortened
        result.append(frame)
    return result


def hair_mask(name, action, sheet):
    """Restrict source hair hues to the reviewed head/ponytail pixel regions.

    The region excludes the caster's blue staff orb and the sniper's pink muzzle
    flash, hands and knees. Skin, headphones, black horns and clothing stay intact.
    """
    data = np.array(sheet).astype(int)
    red,green,blue = data[:,:,:3].transpose(2,0,1)
    yy,xx = np.indices(red.shape)
    # Reviewed windows are written in 256px atlas space; compare in that space.
    yy = yy*256/ATLAS
    xx = (xx % ATLAS)*256/ATLAS
    index = np.indices(red.shape)[1] // ATLAS
    if name.endswith('sniper'):
        mask = (red > blue) & (blue >= green-3) & (red > green*1.24) & (red > 50)
        if action == 'move':
            region = (yy < 132) | ((xx < 111) & (yy < 150))
        elif action == 'attack':
            region = (xx < 170) & ((yy < 133) | (xx < 111))
        else:
            region = (xx < 160) & (((index < 2) & ((yy < 137) | (xx < 112))) |
                ((index >= 2) & ((yy < 143) | ((xx >= 125) & (yy < 154)))))
    else:
        mask = (blue > red+6) & (blue > green+6) & (blue > 75)
        if action == 'move':
            region = (xx < 153) & (yy < 143)
        elif action == 'attack':
            region = (xx < 157) & (yy < 144)
        else:
            region = (xx < 154) & ((yy < 145) | ((index >= 2) & (xx >= 120) & (yy < 158)))
    mask &= region & (data[:,:,3] == 255)
    # Death particles and source label flecks may share the hair hue. Keep only
    # the principal connected character silhouette, never detached decorations.
    for frame in range(sheet.width//ATLAS):
        occupied = data[:,frame*ATLAS:(frame+1)*ATLAS,3] == 255
        seen = np.zeros_like(occupied)
        largest = []
        for y,x in zip(*np.nonzero(occupied)):
            if seen[y,x]: continue
            pending = [(x,y)]; component = []; seen[y,x] = True
            while pending:
                px,py = pending.pop(); component.append((px,py))
                for dy in (-1,0,1):
                    for dx in (-1,0,1):
                        nx,ny = px+dx,py+dy
                        if 0<=nx<ATLAS and 0<=ny<sheet.height and occupied[ny,nx] and not seen[ny,nx]:
                            seen[ny,nx] = True; pending.append((nx,ny))
            if len(component)>len(largest): largest=component
        silhouette = np.zeros_like(occupied)
        for x,y in largest: silhouette[y,x] = True
        mask[:,frame*ATLAS:(frame+1)*ATLAS] &= silhouette
    return mask


def hair_variant(name, action, sheet, colors):
    """Map only selected hair pixels through a locked three-tone ramp."""
    data = np.array(sheet)
    mask = hair_mask(name,action,sheet)
    rgb = data[mask,:3].astype(float)
    light = rgb @ np.array([.2126,.7152,.0722])
    # Quantize the source shading to three stable tones before recoloring.
    thresholds = (55,118) if name.endswith('sniper') else (95,157)
    tones = np.where(light < thresholds[0],0,np.where(light < thresholds[1],1,2))
    data[mask,:3] = np.array(colors,dtype='uint8')[tones]
    return Image.fromarray(data)


def align_rhodes_attack_face(name, sheet, walk):
    """Match eyes, cheek scale and bangs to the canonical walking face.

    Reviewed atlas-space face windows exclude the ponytail, outer headphones,
    horns, neck, weapon and arms. Only the inner head pixels are transplanted;
    the attack's lean, outer hair silhouette and body pose remain authored.
    Caster pixels at x >= 157, including its detached spell, are never touched.
    """
    if name.endswith('sniper'):
        source_box=(122,111,147,129)
        shifts=[(3,5),(5,5),(6,5),(4,5)]
    else:
        source_box=(119,119,145,139)
        shifts=[(7,5),(7,5),(6,5),(7,4)]
    k=ATLAS/256
    source_box=tuple(round(v*k) for v in source_box)
    shifts=[(round(dx*k),round(dy*k)) for dx,dy in shifts]
    face=walk.crop(source_box)
    result=sheet.copy()
    windows=[]
    for index,(dx,dy) in enumerate(shifts):
        x0,y0,x1,y1=source_box
        destination=(index*ATLAS+x0+dx,y0+dy)
        result.paste(face,destination)
        windows.append([x0+dx,y0+dy,x1+dx,y1+dy])
    return result, {'source_action':'move','source_frame':0,
                    'source_box':list(source_box),'attack_windows':windows,
                    'method':'canonical inner head pixels; outer hair, pose and weapon preserved'}


def isolated_vehicle_body(image):
    """Remove disconnected adjacent dark vehicle slivers from idle/attack cells."""
    data=np.array(image);live=data[:,:,3]>0;seen=np.zeros_like(live);groups=[]
    for y,x in zip(*np.nonzero(live)):
        if seen[y,x]:continue
        q=[(int(x),int(y))];seen[y,x]=True;p=[]
        while q:
            px,py=q.pop();p.append((px,py))
            for dy in (-1,0,1):
                for dx in (-1,0,1):
                    nx,ny=px+dx,py+dy
                    if 0<=nx<live.shape[1] and 0<=ny<live.shape[0] and live[ny,nx] and not seen[ny,nx]:seen[ny,nx]=True;q.append((nx,ny))
        groups.append(p)
    main=max(groups,key=len)
    right=max(x for x,y in main)
    for part in groups:
        if part is main:continue
        if min(x for x,y in part)>right:
            for x,y in part:data[y,x]=0
    return Image.fromarray(data)


def clean_rhodes_labels(image):
    """Remove detached thin frame-number remnants at authored crop edges."""
    data=np.array(image)
    occupied=data[:,:,3]>0
    seen=np.zeros_like(occupied)
    height,width=occupied.shape
    for y in range(height):
        for x in range(width):
            if not occupied[y,x] or seen[y,x]: continue
            pending=[(x,y)]; component=[]; seen[y,x]=True
            while pending:
                px,py=pending.pop(); component.append((px,py))
                for nx,ny in ((px-1,py),(px+1,py),(px,py-1),(px,py+1)):
                    if 0<=nx<width and 0<=ny<height and occupied[ny,nx] and not seen[ny,nx]:
                        seen[ny,nx]=True; pending.append((nx,ny))
            xs=[px for px,py in component]; ys=[py for px,py in component]
            edge=min(ys)==0 or max(ys)==height-1
            if edge and max(ys)-min(ys)<12 and max(xs)-min(xs)<40:
                for px,py in component: data[py,px]=0
    return Image.fromarray(data)


def cells(number, xs, top, bottom, checker=False):
    return [(number, (xs[i], top, xs[i+1], bottom), checker) for i in range(len(xs)-1)]


def grid(number, row, rows, top=0, bottom=None):
    image = Image.open(SOURCE / ('reference_%02d.jpg' % number))
    height = image.height if bottom is None else bottom
    y0 = round(top + (height-top)*row/rows)
    y1 = round(top + (height-top)*(row+1)/rows)
    return cells(number, [round(image.width*i/8) for i in range(9)], y0, y1)


def specs():
    result = {}
    result['lungmen_helicopter'] = {action: cells(1,[0,182,346,508,668,821,975,1130,1280],row*160,(row+1)*160)
        for row,action in enumerate(['idle','attack','move','down'])}
    result['lungmen_armored_car'] = {action: cells(2,[0,178,339,496,654,815,970,1128,1280],top,bottom)
        for action,top,bottom in [('idle',80,228),('attack',263,414),('move',447,586)]}
    for index, name in enumerate(['lungmen_police_melee','lungmen_police_ranged']):
        result[name] = {'move': cells(4,list(range(0,1281,160)),100+index*255,335+index*255),
            'attack': cells(3,[0,105,207,308,410,514,617,713,818],138+index*253,281+index*253,True),
            'down': cells(3,[818,917,1032,1143,1280],138+index*253,281+index*253,True)}
    result['heisuo'] = {}
    for row, action in enumerate(['move_side','slash_side','thrust_side','down_side']):
        result['heisuo'][action] = grid(6,row,4)
    result['heisuo']['thrust_side'] = cells(6,list(range(0,1281,160)),340,480)
    result['heisuo']['thrust_side'][3] = (6,(480,340,800,480),False)
    result['heisuo']['thrust_side'][4] = (6,(480,340,800,480),False)
    row_cuts=[0,100,188,272,350,435,515,589,640]
    for row, action in enumerate(['move_front','slash_front','thrust_front_side_reference','down_front',
                                'move_back','slash_back','thrust_back_side_reference','down_back']):
        if 'side_reference' not in action:
            result['heisuo'][action] = cells(7,list(range(0,1281,160)),row_cuts[row],row_cuts[row+1])
    result['heisuo']['thrust_front'] = grid(5,0,2)
    result['heisuo']['thrust_back'] = grid(5,1,2)
    attack_y = [(37,99),(118,176),(197,263),(284,350)]
    down_y = [(39,101),(116,179),(195,266),(280,352)]
    walk_y = [(394,456),(464,516),(525,575),(582,628)]
    for row, name in enumerate(['rhodes_reserve_melee','rhodes_reserve_sniper','rhodes_reserve_defender','rhodes_reserve_caster']):
        result[name] = {'attack': cells(8,[115,245,370,505,625],*attack_y[row]),
            'down': cells(8,[809,914,1020,1133,1270],*down_y[row]),
            'move': cells(8,[164,277,398,523,645,764,888,1007,1137],*walk_y[row])}
    return result


def generated_crop(number, box):
    """Scale authoritative crop coordinates without resampling the source pixels."""
    original=Image.open(SOURCE / ('reference_%02d.jpg' % number))
    image=Image.open(GENERATED / ('reference_%02d.png' % number)).convert('RGBA')
    sx,sy=image.width/original.width,image.height/original.height
    converted=tuple(round(value*(sx if index%2==0 else sy)) for index,value in enumerate(box))
    image=image.crop(converted)
    data=np.array(image)
    data[:,:,3]=np.where(data[:,:,3]>=128,255,0).astype('uint8')
    data[data[:,:,3]==0,:3]=0
    return Image.fromarray(data)


def validate_generated():
    """Reject missing transparency or substantial pose/layout drift before packing.

    This quantitative check is deliberately followed by human/agent visual review;
    matching silhouettes does not prove that image generation preserved every pose.
    """
    report=[]
    failures=[]
    for number in range(1,9):
        target=GENERATED / ('reference_%02d.png' % number)
        if not target.exists(): raise FileNotFoundError(target)
        image=Image.open(target)
        if 'A' not in image.getbands(): raise ValueError('No real alpha: '+str(target))
        alpha=np.array(image.getchannel('A'))
        transparent=float((alpha<128).mean())
        if transparent<.3: failures.append('reference_%02d: insufficient transparency'%number)
        original=Image.open(SOURCE / ('reference_%02d.jpg' % number))
        report.append({'source':number,'jpeg_px':list(original.size),'generated_px':list(image.size),
                       'transparent_fraction':transparent,'sha256':hashlib.sha256(target.read_bytes()).hexdigest()})
    comparisons=[]
    for name,actions in specs().items():
        for action,frames in actions.items():
            for index,(number,box,checker) in enumerate(frames):
                before=cutout(number,box,checker)
                after=generated_crop(number,box).resize(before.size,Image.Resampling.NEAREST)
                b=np.array(before); a=np.array(after)
                old=(b[:,:,3]>0)&(b[:,:,:3].mean(2)<125)
                new=(a[:,:,3]>0)&(a[:,:,:3].mean(2)<125)
                union=np.logical_or(old,new).sum()
                overlap=float(np.logical_and(old,new).sum()/max(1,union))
                entry={'asset':name,'action':action,'frame':index,'source':number,'dark_silhouette_iou':round(overlap,4)}
                comparisons.append(entry)
                if overlap<.35: failures.append('%s/%s/%d layout drift IoU %.3f'%(name,action,index,overlap))
    payload={'sources':report,'frames':comparisons,'failures':failures,'visual_review_required':True}
    PREVIEW.mkdir(parents=True,exist_ok=True)
    (PREVIEW/'generated_layout_report.json').write_text(json.dumps(payload,indent=2),encoding='utf-8')
    print('GENERATED_LAYOUT_CHECK',len(comparisons),'frames;',len(failures),'failures')
    if failures: raise ValueError('\n'.join(failures))
    return report


def cutout(number, box, checker):
    if GENERATED_MODE:
        return generated_crop(number,box)
    image = Image.open(SOURCE / ('reference_%02d.jpg' % number)).convert('RGB').crop(box)
    data = np.array(image)
    low = data.min(axis=2)
    spread = data.max(axis=2).astype(int)-low.astype(int)
    candidate = (low > (163 if checker else 222)) & (spread < (24 if checker else 33))
    # Flood only the connected backdrop. Enclosed helmet highlights stay opaque.
    height,width = candidate.shape
    mask = np.zeros_like(candidate)
    queue = deque()
    for x in range(width):
        for y in (0,height-1):
            if candidate[y,x]: mask[y,x]=True; queue.append((x,y))
    for y in range(height):
        for x in (0,width-1):
            if candidate[y,x]: mask[y,x]=True; queue.append((x,y))
    while queue:
        x,y = queue.popleft()
        for nx,ny in ((x-1,y),(x+1,y),(x,y-1),(x,y+1)):
            if 0<=nx<width and 0<=ny<height and candidate[ny,nx] and not mask[ny,nx]:
                mask[ny,nx]=True; queue.append((nx,ny))
    rgba = np.dstack((data,np.where(mask,0,255).astype('uint8')))
    rgba[mask,:3]=0
    # JPEG edge flecks and isolated printed frame-number boxes are not artwork.
    seen=np.zeros_like(mask)
    for y in range(height):
        for x in range(width):
            if mask[y,x] or seen[y,x]: continue
            component=[]; pending=[(x,y)]; seen[y,x]=True
            while pending:
                px,py=pending.pop(); component.append((px,py))
                for nx,ny in ((px-1,py),(px+1,py),(px,py-1),(px,py+1)):
                    if 0<=nx<width and 0<=ny<height and not mask[ny,nx] and not seen[ny,nx]:
                        seen[ny,nx]=True; pending.append((nx,ny))
            xs=[p[0] for p in component]; ys=[p[1] for p in component]
            printed=number==8 and (max(ys)>height-18 or min(ys)<10) and max(xs)-min(xs)<24 and max(ys)-min(ys)<18
            if len(component)<35 or printed:
                for px,py in component: rgba[py,px]=0
    return Image.fromarray(rgba)


def anchor(image):
    """Use a compact dark lower-body window; ignore long pale weapon effects."""
    data = np.array(image)
    dark = (data[:,:,3]>0) & (data[:,:,:3].mean(axis=2)<120)
    rows = dark.sum(axis=1)
    valid = np.flatnonzero(rows > max(3, rows.max()*.12))
    foot = int(valid[-1]+1)
    lower = dark[max(0,foot-round(image.height*.28)):foot]
    weights = lower.sum(axis=0)
    center = float((np.arange(image.width)*weights).sum()/max(1,weights.sum()))
    return center,foot


def resource(name, actions, size):
    lines = ['[gd_resource type="SpriteFrames" load_steps=%d format=3]' % (1+len(actions)+sum(len(a) for a in actions.values())),'']
    for action in actions:
        lines += ['[ext_resource type="Texture2D" path="res://resources/texture/floor4/enemies/%s_%s.png" id="%s"]' % (name,action,action)]
    for action, frames in actions.items():
        for index in range(len(frames)):
            lines += ['', '[sub_resource type="AtlasTexture" id="%s_%d"]' % (action,index),
                'atlas = ExtResource("%s")' % action,
                'region = Rect2(%d, 0, %d, %d)' % (index*size,size,size)]
    lines += ['', '[resource]', 'animations = [']
    entries = []
    for action, frames in actions.items():
        entries.append('{"frames": [%s], "loop": %s, "name": &"%s", "speed": %.1f}' % (
            ', '.join('{"duration": 1.0, "texture": SubResource("%s_%d")}' % (action,i) for i in range(len(frames))),
            'false' if action.startswith(('down','attack','slash','thrust')) else 'true', action, 10.0 if action!='idle' else 8.0))
    lines += [',\n'.join(entries),']','']
    (ANIMATION/(name+'_frames.tres')).write_text('\n'.join(lines),encoding='utf-8')


def main():
    global GENERATED_MODE, PREVIEW, ATLAS
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-dir',type=Path)
    parser.add_argument('--validate-generated',action='store_true',help='Check transparent source layouts without rebuilding resources')
    parser.add_argument('--generated',action='store_true',help='Use validated transparent PNG sheets instead of JPEG backdrop removal')
    parser.add_argument('--legacy-jpeg',action='store_true',help='Explicitly opt into the old JPEG threshold backdrop-removal pipeline')
    parser.add_argument('--only',nargs='+',choices=list(specs()),help='Rebuild only named assets and preserve other manifest entries')
    parser.add_argument('--preview-dir',type=Path,help='External preview output directory')
    args=parser.parse_args()
    if args.preview_dir: PREVIEW=args.preview_dir
    if args.legacy_jpeg and (args.generated or args.validate_generated):
        parser.error('--legacy-jpeg cannot be combined with --generated or --validate-generated')
    if not args.legacy_jpeg:
        transparent_sources=validate_generated()
        if args.validate_generated: return
        GENERATED_MODE=True
    for directory in (SOURCE,TEXTURE,ANIMATION,PREVIEW): directory.mkdir(parents=True,exist_ok=True)
    if args.source_dir:
        for number in range(1,9):
            match=next(args.source_dir.glob(str(number)+'-*.jpg'))
            shutil.copyfile(match,SOURCE/('reference_%02d.jpg'%number))
    manifest={'schema':2,'method':'scaled authored source cells, real alpha' if GENERATED_MODE else 'manual source cells, flood backdrop',
        'sources':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in SOURCE.glob('*.jpg')},'assets':{}}
    if GENERATED_MODE: manifest['transparent_sources']=transparent_sources
    if args.only:
        manifest=json.loads((SOURCE/'manifest.json').read_text(encoding='utf-8'))
    preview_rows=[]
    summary_rows=[]
    for name, definition in specs().items():
        if args.only and name not in args.only: continue
        vehicle=name.startswith('lungmen_') and 'police' not in name
        size=96 if vehicle or name.startswith('rhodes_') or name=='heisuo' else 64
        if name in RHODES_REPAIRED: size=256
        if name=='heisuo': size=160
        if name=='lungmen_helicopter': size=96*HELICOPTER_DENSITY
        hd=HD_ASSETS.get(name)
        if hd: size=hd[1]
        ATLAS=size
        actions={action:[cutout(*spec) for spec in frames] for action,frames in definition.items()}
        helicopter_crops=None;helicopter_body_width=None
        if name=='lungmen_helicopter' and GENERATED_MODE:
            actions,helicopter_crops,helicopter_body_width=helicopter_frames()
        if name == 'lungmen_armored_car':
            actions['move'] = [primary_body(frame, index) for index, frame in enumerate(actions['move'])]
            for action in ('idle','attack'):
                actions[action]=[isolated_vehicle_body(frame) for frame in actions[action]]
        if name.startswith('rhodes_'):
            actions={action:[clean_rhodes_labels(frame) for frame in frames] for action,frames in actions.items()}
        if name in RHODES_REPAIRED:
            actions['move']=repaired_walk(name)
        palette_actions = dict(actions)
        if name in RHODES_REPAIRED:
            palette_actions['move'] = repaired_walk(name,shorten=False)
        base_action='move_side' if name=='heisuo' else 'move'
        basis=palette_actions[base_action][0]
        body_box=basis.getchannel('A').getbbox()
        body_height=64 if name in RHODES_REPAIRED else (40 if name=='heisuo' else 26)
        color_limit=96 if hd or name in ('heisuo','lungmen_helicopter') or name in RHODES_REPAIRED else 32
        density=HELICOPTER_DENSITY if name=='lungmen_helicopter' else 1
        scale=(50*density/(body_box[2]-body_box[0])) if vehicle else (body_height/(body_box[3]-body_box[1]))
        if helicopter_body_width is not None:scale=50*density/helicopter_body_width
        source_scales={number:scale for number in range(1,9)}
        if name=='heisuo':
            for number,action in [(5,'thrust_front'),(7,'move_front')]:
                bbox=actions[action][0].getbbox(); source_scales[number]=body_height/(bbox[3]-bbox[1])
        if name.startswith('lungmen_police'):
            bbox=actions['attack'][0].getbbox(); source_scales[3]=26/(bbox[3]-bbox[1])
        if name=='heisuo':
            if GENERATED_MODE:
                actions=heisuo_clean_actions(actions)
                palette_actions=dict(actions)
            actions['move_side']=side_walk_sheet(HEISUO_WALK)[0]
            palette_actions['move_side']=actions['move_side']
        # Extract palette BEFORE pixel conversion; one source-derived locked palette per enemy.
        swatch=Image.new('RGB',(sum(f.width for frames in palette_actions.values() for f in frames),max(f.height for frames in palette_actions.values() for f in frames)))
        xpos=0
        for frames in palette_actions.values():
            for frame in frames:
                swatch.paste(frame.convert('RGB'),(xpos,0)); xpos+=frame.width
        palette=swatch.quantize(colors=color_limit,method=Image.Quantize.MEDIANCUT,dither=Image.Dither.NONE)
        offset=32 if name in RHODES_REPAIRED else (20 if name=='heisuo' else (13 if size==64 else 15))
        if name=='lungmen_helicopter': offset=15*HELICOPTER_DENSITY
        if hd: offset=hd[2]
        asset={'frame_px':[size,size],'anchor_px':[size//2,size//2+offset],'scale':scale,
               'body_height_px':body_height,'palette_limit':color_limit,'actions':{}}
        asset['source_scales']={str(number):value for number,value in source_scales.items() if any(spec[0]==number for specs in definition.values() for spec in specs)}
        action_scales={action:scale for action in actions}
        if name=='heisuo':
            first=actions['move_side'][0]; _,foot=anchor(first)
            action_scales['move_side']=body_height/(foot-first.getbbox()[1])
            asset['walk_repair']={'source':str(HEISUO_WALK.relative_to(ROOT)).replace('\\','/'),
                'sha256':hashlib.sha256(HEISUO_WALK.read_bytes()).hexdigest(),'grid':[8,1],
                'method':'ImageGen side-walk: passing boots at frames 1/5, opposite spread contacts at 3/7'}
            asset['action_scales']=action_scales
        if name=='lungmen_helicopter':
            asset['texture_density']=HELICOPTER_DENSITY
            asset['world_body_width_px']=50
            asset['native_body_width_px']=50*HELICOPTER_DENSITY
        if name.startswith('rhodes_'):
            attack_box=actions['attack'][0].getbbox()
            action_scales['attack']=action_scales['down']=body_height/(attack_box[3]-attack_box[1])
            asset['action_scales']=action_scales
        if name in RHODES_REPAIRED:
            # Match heads across the standing supplement and crouched authored firing pose.
            # Visually checked face widths in reference_08_walk and reference_08.
            # Whole-alpha bounds include hair, staff and crouched legs, so cannot calibrate size.
            walk_face,attack_face=(37,20) if name.endswith('sniper') else (35,21)
            action_scales['attack']=action_scales['down']=scale*walk_face/attack_face
            asset['action_scales']=action_scales
            asset['face_width_calibration']={'move':walk_face,'attack':attack_face}
            asset['walk_repair']={'source':'art_source/generated/floor4/enemies/reference_08_walk.png',
                'sha256':hashlib.sha256(RHODES_WALK.read_bytes()).hexdigest(),
                'layout':[8,2],'row':RHODES_REPAIRED.index(name),
                'method':'fixed authored upper body, source-pixel two-leg small-angle contact/passing cycle; lower body only nearest compression',
                'leg_height_ratio':WALK_LEG_RATIO,
                'hip_source_y':270 if name.endswith('sniper') else 236,
                'preserved_upper_body_scale':scale}
        packed_sheets={}
        for action, frames in actions.items():
            sheet=Image.new('RGBA',(size*len(frames),size))
            bounds=[]
            for index, frame in enumerate(frames):
                scale=source_scales[definition[action][index][0]]
                if name.startswith('rhodes_'): scale=action_scales[action]
                if name=='heisuo' and action=='move_side': scale=action_scales[action]
                if hd: scale*=hd[0]
                cx,foot=anchor(frame)
                resized=frame.resize((round(frame.width*scale),round(frame.height*scale)),Image.Resampling.NEAREST)
                rgba=resized.convert('RGB').quantize(palette=palette,dither=Image.Dither.NONE).convert('RGBA')
                rgba.putalpha(resized.getchannel('A'))
                px=np.array(rgba); px[px[:,:,3]==0,:3]=0; rgba=Image.fromarray(px)
                left=round(size//2-cx*scale); top=round(asset['anchor_px'][1]-foot*scale)
                bbox=rgba.getchannel('A').getbbox()
                if bbox and not (0<=left+bbox[0]<left+bbox[2]<=size and 0<=top+bbox[1]<top+bbox[3]<=size):
                    raise ValueError('Clipping '+name+' '+action+' '+str(index)+' '+str((scale,left,top,bbox,cx,foot)))
                sheet.alpha_composite(rgba,(index*size+left,top))
                bounds.append([left+bbox[0],top+bbox[1],left+bbox[2],top+bbox[3]])
            destination=TEXTURE/(name+'_'+action+'.png')
            pixels=np.array(sheet)
            occupied=pixels[:,:,3]>0
            padded=np.pad(occupied,1)
            neighbors=np.zeros_like(occupied,dtype='uint8')
            for dy in range(3):
                for dx in range(3):
                    if dx==1 and dy==1: continue
                    neighbors+=padded[dy:dy+occupied.shape[0],dx:dx+occupied.shape[1]]
            pixels[occupied & (neighbors==0)]=0
            sheet=Image.fromarray(pixels)
            bounds=[list(sheet.crop((i*size,0,(i+1)*size,size)).getbbox()) for i in range(len(frames))]
            assert set(sheet.getchannel('A').get_flattened_data())<={0,255}
            assert len({p[:3] for p in sheet.get_flattened_data() if p[3]})<=color_limit
            sheet.save(destination,optimize=True)
            packed_sheets[action]=sheet
            asset['actions'][action]={'frames':len(frames),'source_crops':definition[action],'bounds':bounds,'sha256':hashlib.sha256(destination.read_bytes()).hexdigest()}
            if name in RHODES_REPAIRED and action=='move':
                asset['actions'][action]['source_crops']={'source':'reference_08_walk.png','grid':[8,2],'row':RHODES_REPAIRED.index(name)}
            if name=='heisuo' and GENERATED_MODE and action in ('slash_side','move_front','slash_front','move_back','slash_back','down_back'):
                asset['actions'][action]['crop_method']='complete source-row alpha components, excludes adjacent rows; see heisuo_clean_actions'
            if name=='heisuo' and action=='move_side':
                asset['actions'][action]['source_crops']={'source':'heisuo_move_side.png','grid':[8,1],'row':0}
            if helicopter_crops is not None:
                asset['actions'][action]['source_crops']={'source':'reference_01.png','generated_px_crops':helicopter_crops[action],
                    'method':'eight separate connected bodies; detached blade/debris components assigned by nearest body'}
            preview_rows.append((name+'/'+action,sheet))
        if name in RHODES_REPAIRED:
            repaired,calibration=align_rhodes_attack_face(name,packed_sheets['attack'],packed_sheets['move'])
            destination=TEXTURE/(name+'_attack.png')
            repaired.save(destination,optimize=True)
            preview_rows=[(label,repaired if label==name+'/attack' else preview_sheet)
                          for label,preview_sheet in preview_rows]
            asset['attack_face_alignment']=calibration
            asset['actions']['attack']['sha256']=hashlib.sha256(destination.read_bytes()).hexdigest()
            asset['actions']['attack']['bounds']=[list(repaired.crop((i*size,0,(i+1)*size,size)).getbbox()) for i in range(len(actions['attack']))]
        resource(name,actions,size)
        if name in RHODES_REPAIRED:
            asset['hair_variants'] = []
            for color_name,colors in HAIR_COLORS.items():
                variant_name = name+'_hair_'+color_name
                for action in actions:
                    sheet = Image.open(TEXTURE/(name+'_'+action+'.png')).convert('RGBA')
                    variant = hair_variant(name,action,sheet,colors)
                    variant.save(TEXTURE/(variant_name+'_'+action+'.png'),optimize=True)
                resource(variant_name,actions,size)
                asset['hair_variants'].append({'name':color_name,'frames':'res://resources/animation/floor4/'+variant_name+'_frames.tres',
                    'palette':[list(c) for c in colors],'method':'source-hue mask within reviewed head and ponytail regions; non-hair RGBA unchanged'})
        manifest['assets'][name]=asset
        move=base_action
        attack='slash_side' if name=='heisuo' else 'attack'
        down='down_side' if name=='heisuo' else ('down' if 'down' in actions else 'move')
        chosen=[(move,0),(attack,len(actions[attack])//2),(down,len(actions[down])-1)]
        chosen.append(('thrust_front',4) if name=='heisuo' else (move,len(actions[move])//2))
        summary_rows.append((name,size,chosen))
        print('PACK_PASS',name, sum(map(len,actions.values())),'frames')
    (SOURCE/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,separators=(',',':'))+'\n',encoding='utf-8')
    width=max(sheet.width*2 for _,sheet in preview_rows)+16
    height=sum(sheet.height*2+28 for _,sheet in preview_rows)
    board=Image.new('RGBA',(width,height),(66,72,83,255))
    draw=ImageDraw.Draw(board)
    y=0
    for label,sheet in preview_rows:
        draw.text((8,y+5),label,fill='white')
        preview=sheet.resize((sheet.width*2,sheet.height*2),Image.Resampling.NEAREST)
        board.alpha_composite(preview,(8,y+23))
        y+=sheet.height*2+28
    board.convert('RGB').save(PREVIEW/'all_actions_dark.jpg',quality=95)
    spacing=max(size*2 for _,size,_ in summary_rows)+14
    summary_width=spacing*4+16
    summary=Image.new('RGBA',(summary_width,sum(size*4+64 for _,size,_ in summary_rows)),(40,43,51,255))
    draw=ImageDraw.Draw(summary)
    y=0
    for name,size,chosen in summary_rows:
        draw.text((8,y+5),name+' / same frames on dark and bright backgrounds / 2x nearest',fill='white')
        for variant,background in enumerate([(40,43,51,255),(211,213,204,255)]):
            top=y+25+variant*(size*2+16)
            draw.rectangle((0,top,summary_width,top+size*2+15),fill=background)
            for column,(action,index) in enumerate(chosen):
                sheet=Image.open(TEXTURE/(name+'_'+action+'.png')).convert('RGBA')
                frame=sheet.crop((index*size,0,(index+1)*size,size)).resize((size*2,size*2),Image.Resampling.NEAREST)
                summary.alpha_composite(frame,(8+column*spacing,top))
                draw.text((8+column*spacing,top+size*2),action+'/'+str(index),fill='white' if variant==0 else 'black')
        y+=size*4+64
    summary.convert('RGB').save(PREVIEW/'contact_sheet.jpg',quality=95)
    print('Preview:',PREVIEW/'contact_sheet.jpg')


if __name__=='__main__': main()
