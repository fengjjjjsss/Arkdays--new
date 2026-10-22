"""Offline integration checks for the single-source collectible table."""
import copy
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from build_collectibles_json import OUTPUT, SOURCE, parse_document


class CollectibleTableTests(unittest.TestCase):
    def setUp(self):
        self.text = SOURCE.read_text(encoding="utf-8")
        self.data = parse_document(self.text)

    def test_initial_table_is_lossless(self):
        self.assertEqual(self.data, json.loads(OUTPUT.read_text(encoding="utf-8")))
        ids = {item["collectible_id"] for item in self.data["collectibles"]}
        self.assertIn("hot_water_kettle", ids)
        self.assertEqual(len(ids), len(self.data["collectibles"]))

    def test_edit_then_generate_and_check_without_touching_runtime(self):
        original = OUTPUT.read_bytes()
        old_line = next(line for line in self.text.splitlines() if line.startswith("| C001 |"))
        cells = [cell.strip() for cell in old_line.strip("|").split("|")]
        cells[1] = "测试名称"
        cells[3] = "测试说明"
        cells[5] = '{"clear_heal":1.25}'
        cells[6] = "false"
        edited = self.text.replace(old_line, "| " + " | ".join(cells) + " |")
        expected = copy.deepcopy(self.data)
        expected["collectibles"][0].update(display_name="测试名称", description="测试说明",
                                            effect_parameters={"clear_heal": 1.25}, enabled=False)
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "collectibles.md"
            output = Path(folder) / "collectibles.json"
            source.write_text(edited, encoding="utf-8")
            output.write_bytes(original)
            command = [sys.executable, str(Path(__file__).with_name("build_collectibles_json.py")),
                       "--source", str(source), "--output", str(output)]
            failed = subprocess.run(command + ["--check"], capture_output=True)
            self.assertNotEqual(failed.returncode, 0)
            self.assertEqual(output.read_bytes(), original)
            subprocess.run(command, check=True, capture_output=True)
            self.assertEqual(json.loads(output.read_text(encoding="utf-8")), expected)
            generated = output.read_bytes()
            subprocess.run(command + ["--check"], check=True, capture_output=True)
            self.assertEqual(output.read_bytes(), generated)
        self.assertEqual(OUTPUT.read_bytes(), original)

    def test_delete_unreferenced_row_removes_definition(self):
        text = "\n".join(line for line in self.text.splitlines() if not line.startswith("| C001 |"))
        self.assertNotIn("C001", {item["collectible_id"] for item in parse_document(text)["collectibles"]})

    def test_delete_boss_row_requires_reference_update(self):
        text = "\n".join(line for line in self.text.splitlines() if not line.startswith("| C034 |"))
        with self.assertRaisesRegex(ValueError, "references missing collectible C034"):
            parse_document(text)
        fixed = text.replace('"C034"', '"C035"')
        self.assertEqual(len(parse_document(fixed)["collectibles"]), len(self.data["collectibles"]) - 1)

    def test_disabling_boss_preserves_identity_and_reference(self):
        line = next(line for line in self.text.splitlines() if line.startswith("| C034 |"))
        edited = self.text.replace(line, line.replace(" | true |", " | false |", 1))
        data = parse_document(edited)
        self.assertFalse(next(x for x in data["collectibles"] if x["collectible_id"] == "C034")["enabled"])
        self.assertEqual(data["boss_drops"], self.data["boss_drops"])

    def test_duplicate_identity_and_bad_json_fail(self):
        line = next(line for line in self.text.splitlines() if line.startswith("| C001 |"))
        with self.assertRaisesRegex(ValueError, "duplicate collectible ID"):
            parse_document(self.text.replace(line, line + "\n" + line))
        with self.assertRaises(ValueError):
            parse_document(self.text.replace(line, line.replace('{"clear_heal":0.5}', '{"clear_heal":NaN}')))


if __name__ == "__main__":
    unittest.main()
