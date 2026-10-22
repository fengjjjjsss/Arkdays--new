"""Resource traversal regression: authored references, defaults and stale declarations."""
import json
from pathlib import Path
import tempfile
import unittest

from campaign_data import parse_level, parse_wave, room_level
from campaign_report import render


class CampaignDataTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / 'enemy.tscn').write_text('[gd_scene format=3]\n', encoding='utf-8')
        self.wave = self.root / 'wave.tres'
        self.wave.write_text('''[gd_resource type="Resource" format=3]
[ext_resource id="e" uid="uid://unused" path="res://enemy.tscn" type="PackedScene"]
[sub_resource type="Resource" id="unused"]
enemy_scene = ExtResource("missing")
count = 999
[sub_resource type="Resource" id="entry"]
enemy_scene = ExtResource("e")
[sub_resource type="Resource" id="group"]
spawn_entries = Array[Resource]([SubResource("entry")])
start_delay = 1.5
[resource]
spawn_groups = Array[Resource]([SubResource("group")])
''', encoding='utf-8')
        self.level = self.root / 'level.tres'
        self.level.write_text('''[gd_resource type="Resource" format=3]
[ext_resource path="res://gone.tres" id="stale" type="Resource"]
[ext_resource id="active" type="Resource" uid="uid://abc" path="res://wave.tres"]
[resource]
waves = Array[Resource]([ExtResource("active"), ExtResource("active")])
''', encoding='utf-8')

    def test_level_uses_array_order_and_duplicates_not_declarations(self):
        self.assertEqual(parse_level(self.level, self.root), [self.wave, self.wave])

    def test_typed_array_script_is_not_a_wave(self):
        content = self.level.read_text(encoding='utf-8')
        content = content.replace('[resource]', '[ext_resource type="Script" path="res://missing_type.gd" id="type"]\n[resource]')
        content = content.replace('Array[Resource]', 'Array[ExtResource("type")]')
        self.level.write_text(content, encoding='utf-8')
        self.assertEqual(parse_level(self.level, self.root), [self.wave, self.wave])

    def test_wave_ignores_unreferenced_subresources_and_applies_defaults(self):
        wave = parse_wave(self.wave, self.root)
        self.assertEqual(wave['total'], 1)
        self.assertEqual(wave['groups'][0]['delay'], 1.5)
        self.assertTrue(wave['wait'])

    def test_active_missing_reference_fails(self):
        self.wave.unlink()
        with self.assertRaises(FileNotFoundError):
            parse_level(self.level, self.root)

    def test_room_uses_wave_spawner_assignment(self):
        scene = self.root / 'room.tscn'
        scene.write_text('''[gd_scene format=3]
[ext_resource type="Resource" path="res://level.tres" id="l"]
[node name="Room" type="Node2D"]
[node name="WaveSpawner" parent="." index="0"]
level_config = ExtResource("l")
''', encoding='utf-8')
        self.assertEqual(room_level(scene, self.root), self.level)

    def test_observations_keep_longest_sample_and_do_not_invent_peak(self):
        path = self.root / 'pacing.json'
        path.write_text(json.dumps({'rooms': [{'room': 'x', 'seconds': 2, 'peak_enemies': 9},
                                             {'room': 'x', 'seconds': 3, 'peak_enemies': 4}]}))
        report = render([], 'hotspots', [path])
        self.assertIn('x | 3 | 4', report)
        self.assertNotIn('x | 2 | 9', report)
        with self.assertRaises(ValueError):
            render([], 'hotspots', [])


if __name__ == '__main__':
    unittest.main()
