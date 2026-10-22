"""Shared read-only geometry helpers; no whole-chapter rebuild entry point."""
from pathlib import Path


from PIL import Image

ROOT=Path(__file__).resolve().parents[2]

def validate_layout(room):
    """Check authoring errors before emitting the editable TileMapLayer."""
    from collections import deque
    grid=room['layout']
    assert len(grid)==24 and all(len(row)==32 for row in grid),room['id']+' grid'
    floors={(x,y) for y,row in enumerate(grid) for x,ch in enumerate(row) if ch!='#'}
    start=tuple(room['player_cell']); seen={start}; queue=deque([start])
    while queue:
        x,y=queue.popleft()
        for point in [(x+1,y),(x-1,y),(x,y+1),(x,y-1)]:
            if point in floors and point not in seen:
                seen.add(point);queue.append(point)
    assert seen==floors,room['id']+' disconnected floor island'
    points=[room['player_cell'],room['gate_cell']]
    points += [p['cell'] if isinstance(p,dict) else p for p in room['spawn_cells']]
    points += [p['cell'] if isinstance(p,dict) else p for name,p in room['checkpoints'].items() if not name.startswith('N')]
    for x,y in points:
        assert (x,y) in seen,(room['id'],x,y,'unreachable marker')
        assert all((a,b) in floors for a in range(x-1,x+2) for b in range(y-1,y+2)),(room['id'],x,y,'marker requires a 3x3 clear pad')
    if room['id']=='arena':
        assert all((x,y) in floors for x in range(9,23) for y in range(8,17)), 'Boss 224x144 clear core'
    print(f"{room['id']}: {len(floors)} connected floor cells; {len(points)} markers on 3x3 clear pads")
    for name,p in room['checkpoints'].items():
        p=p['cell'] if isinstance(p,dict) else p
        assert tuple(p) in seen,(room['id'],name,'unreachable narrow point')
    for passage in room.get('narrow_passages',[]):
        a,b,c,d=passage['rect']
        assert all((x,y) in floors for x in range(a,c+1) for y in range(b,d+1)),(room['id'],'blocked narrow route')
    for spawn in room['spawn_cells']:
        if isinstance(spawn,dict):
            for x,y in spawn.get('gate_cells',[]):
                assert all(p in seen for p in [(x,y),(x,y+1)]),(room['id'],'door and spawn floor')
                assert all((a,b) in floors for a in range(x-1,x+2) for b in range(y,y+3)),(room['id'],x,y,'each door landing needs 3x3 margin')
    if room.get('battlefield'):
        import math
        landings=[(x,y+1) for spawn in room['spawn_cells'] for x,y in spawn['gate_cells']]
        assert min(math.dist(room['player_cell'],p) for p in landings)>=5,(room['id'],'player closer than 80px to a door landing')
        assert room['player_cell']!=room['checkpoints']['W5']['cell'],(room['id'],'player occupies patrol merge W5')
        for guard in room.get('initial_guards',[]):
            point=room['checkpoints'][guard['checkpoint']]['cell']
            assert min(math.dist(point,p) for p in landings)>=2,(room['id'],'guard less than32px from a door landing')
        for wave in room.get('waves',[]):
            for group in wave['groups']:
                if any(name.startswith('N') for name in group['route']):
                    assert all(entry['enemy'] in ['hound','fast','basic'] for entry in group['entries']),(room['id'],'large-body actor routed through narrow attack')
    atlases=[Image.open(ROOT/'resources/texture/tiles_basic.png').convert('RGBA'),Image.open(ROOT/'resources/texture/floor2/chernobog_tiles.png').convert('RGBA')]
    for y,row in enumerate(grid):
        for x,ch in enumerate(row):
            source,ax,ay=tile_at(room,x,y,ch)
            assert atlases[source].crop((ax*16,ay*16,ax*16+16,ay*16+16)).getextrema()[3]==(255,255),(room['id'],x,y,'transparent ground tile')

def tile_at(room,x,y,ch):
    """Use directional original wall edges and coherent authored floor zones."""
    if ch=='#':
        grid=room['layout']
        def open_at(a,b):
            return 0<=b<len(grid) and 0<=a<len(grid[b]) and grid[b][a]!='#'
        up,down,left,right=(open_at(x,y-1),open_at(x,y+1),open_at(x-1,y),open_at(x+1,y))
        # Every chosen original atlas cell already has a full collision polygon.
        if down and right:return 0,0,1
        if down and left:return 0,0,2
        if up and right:return 0,2,3
        if up and left:return 0,2,3
        if down:return 0,1,0
        if up:return 0,2,0
        return 0,2,0
    tile=(1,0,0)
    surfaces={'road':(1,1,0),'metal':(1,1,3),'hazard':(1,1,1),
              'original_floor':(0,1,1),'supply':(1,0,3)}
    for zone in room.get('surface_zones',[]):
        a,b,c,d=zone['rect']
        if a<=x<=c and b<=y<=d:
            tile=surfaces[zone['surface']]
    # Keep the activated cyan gate visually distinct against its approach pad.
    gx,gy=room['gate_cell']
    if abs(gx-x)<=1 and abs(gy-y)<=1:tile=(0,2,1)
    return tile
