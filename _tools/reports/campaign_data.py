"""Read-only Godot text resource traversal for campaign reports.

References are resolved from assigned properties, never from declaration order.
This intentionally covers authored waves, not runtime summons/reinforcements.
"""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def ext_map(text: str) -> dict[str, str]:
    result = {}
    for header in re.findall(r'^\[ext_resource[^\n]+\]', text, re.M):
        attrs = dict(re.findall(r'(\w+)="([^"]*)"', header))
        if 'id' in attrs and 'path' in attrs:
            result[attrs['id']] = attrs['path']
    return result


def sections(text: str) -> list[tuple[str, str]]:
    hits = list(re.finditer(r'^\[([^\n]+)\]\s*$', text, re.M))
    return [(hit.group(1), text[hit.end():hits[i + 1].start() if i + 1 < len(hits) else len(text)])
            for i, hit in enumerate(hits)]


def assigned(body: str, name: str, default: str = '') -> str:
    match = re.search(r'^' + re.escape(name) + r'\s*=\s*(.*)$', body, re.M)
    return match.group(1).strip() if match else default


def refs(value: str, kind: str) -> list[str]:
    return re.findall(re.escape(kind) + r'\("([^"]+)"\)', value)


def resolve(value: str, root: Path = ROOT) -> Path:
    if not value.startswith('res://'):
        raise ValueError(f'Unsupported resource path: {value}')
    path = (root / value[6:]).resolve()
    if not path.is_relative_to(root.resolve()):
        raise ValueError(f'Resource escapes project: {value}')
    if not path.is_file():
        raise FileNotFoundError(path)
    return path


def resource_body(text: str) -> str:
    return next((body for name, body in sections(text) if name == 'resource'), '')


def parse_level(path: Path, root: Path = ROOT) -> list[Path]:
    text = path.read_text(encoding='utf-8')
    mapping = ext_map(text)
    value = assigned(resource_body(text), 'waves')
    # Array[ExtResource("type")]([...]) contains a type reference outside
    # the actual elements. That script is not an additional wave.
    elements = re.search(r'\(\s*\[(.*)\]\s*\)\s*$', value)
    value = elements.group(1) if elements else value
    return [resolve(mapping[ident], root)
            for ident in refs(value, 'ExtResource')]


def parse_wave(path: Path, root: Path = ROOT) -> dict:
    text = path.read_text(encoding='utf-8')
    mapping = ext_map(text)
    blocks = {}
    for header, body in sections(text):
        match = re.match(r'sub_resource .*\bid="([^"]+)"', header)
        if match:
            blocks[match.group(1)] = body
    body = resource_body(text)
    groups = []
    for ident in refs(assigned(body, 'spawn_groups'), 'SubResource'):
        group = blocks[ident]
        entries = []
        for entry_id in refs(assigned(group, 'spawn_entries'), 'SubResource'):
            entry = blocks[entry_id]
            scene_id = refs(assigned(entry, 'enemy_scene'), 'ExtResource')[0]
            scene = resolve(mapping[scene_id], root)
            count = int(assigned(entry, 'count', '1'))
            if count < 0:
                raise ValueError(f'{path}: negative count')
            entries.append({'scene': scene.relative_to(root).as_posix(), 'count': count})
        groups.append({'point': assigned(group, 'spawn_point_name', '""').strip('"'),
                       'delay': float(assigned(group, 'start_delay', '0')),
                       'patrol': assigned(group, 'patrol_points'), 'entries': entries})
    return {'path': path.relative_to(root).as_posix(),
            'name': assigned(body, 'wave_name', f'"{path.stem}"').strip('"'),
            'delay': float(assigned(body, 'delay_before_start', '0')),
            'wait': assigned(body, 'wait_until_cleared', 'true') == 'true',
            'groups': groups,
            'total': sum(entry['count'] for group in groups for entry in group['entries'])}


def room_level(path: Path, root: Path = ROOT) -> Path | None:
    text = path.read_text(encoding='utf-8')
    mapping = ext_map(text)
    # The authored scene overrides the room's WaveSpawner, not the room root.
    nodes = [body for name, body in sections(text)
             if name.startswith('node ') and ('name="WaveSpawner"' in name or ' parent=' not in name)]
    ids = [ident for node in nodes for ident in refs(assigned(node, 'level_config'), 'ExtResource')]
    if len(ids) > 1:
        raise ValueError(f'{path}: ambiguous level_config assignments')
    return resolve(mapping[ids[0]], root) if ids else None


def find_room(name: str, root: Path = ROOT) -> Path:
    hits = list((root / 'scene').rglob(name if name.endswith('.tscn') else name + '.tscn'))
    if len(hits) != 1:
        raise ValueError(f'Room {name!r}: expected one scene, found {len(hits)}')
    return hits[0]


def room_waves(room: str, root: Path = ROOT) -> list[str]:
    level = room_level(find_room(room, root), root)
    return [path.name for path in parse_level(level, root)] if level else []


def campaign_rooms(root: Path = ROOT) -> list[dict]:
    result = []
    for scene in sorted((root / 'scene').rglob('*.tscn')):
        level = room_level(scene, root)
        if level is not None:
            result.append({'scene': scene.relative_to(root).as_posix(),
                           'level': level.relative_to(root).as_posix(),
                           'waves': [parse_wave(wave, root) for wave in parse_level(level, root)]})
    return result
