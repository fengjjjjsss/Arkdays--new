#!/usr/bin/env python3
"""Exercise editable effect rows without touching runtime files or player saves."""
import json
from pathlib import Path
import tempfile
import unittest
import build_effects_json as builder

ARTIFACTS = Path("D:/myproject/_artifacts/docs_consolidation")


class EffectTableTest(unittest.TestCase):
    def setUp(self):
        self.text = builder.read_doc()
        self.baseline = json.loads(Path(builder.OUT_PATH).read_text(encoding="utf-8"))

    def row_change(self, index, value, sid="w_attack", number="1"):
        lines = self.text.splitlines()
        for position, line in enumerate(lines):
            cells = [cell.strip() for cell in line.strip("|").split("|")]
            if len(cells) == 8 and cells[:2] == [sid, number]:
                if index is None:
                    del lines[position]
                else:
                    cells[index] = value
                    lines[position] = "| " + " | ".join(cells) + " |"
                return "\n".join(lines) + "\n"
        self.fail("missing fixture row")

    def test_lossless_baseline(self):
        self.assertEqual(builder.compile_table(self.text), self.baseline)

    def test_editable_fields(self):
        edits = [(2, "test name", "display", "test name"),
                 (3, "3", "rarity", 3),
                 (4, "test description", "description", "test description"),
                 (5, '{"damage":2.75}', "stats", {"damage": 2.75}),
                 (6, "false", "pool_enabled", False)]
        for column, value, key, expected in edits:
            with self.subTest(field=key):
                result = builder.compile_table(self.row_change(column, value))
                row = result["series"][0]["levels"][0]
                self.assertEqual(row[key], expected)
                if key == "rarity":
                    self.assertEqual(row["min_stage"], 4)
                if key == "description":
                    self.assertEqual(row["short_description"], expected)

    def test_delete_preserves_other_ids(self):
        result = builder.compile_table(self.row_change(None, None))
        self.assertEqual([level["level"] for level in result["series"][0]["levels"]], [2, 3, 4, 5])
        self.assertEqual(sum(len(item["levels"]) for item in result["series"]),
                         sum(len(item["levels"]) for item in self.baseline["series"]) - 1)

    def test_reference_and_parameter_rejection(self):
        for before, after in [('"w_surprise":1', '"missing_series":1'),
                              ('"w_surprise":1', '"w_surprise":999')]:
            with self.subTest(reference=after), self.assertRaises(ValueError):
                builder.compile_table(self.text.replace(before, after))
        for column, value in [(5, '{"unknown_parameter":2}'), (6, '1'), (3, '9')]:
            with self.subTest(value=value), self.assertRaises(ValueError):
                builder.compile_table(self.row_change(column, value))

    def test_cli_check_does_not_write_and_build_is_isolated(self):
        ARTIFACTS.mkdir(parents=True, exist_ok=True)
        runtime_bytes = Path(builder.OUT_PATH).read_bytes()
        with tempfile.TemporaryDirectory(dir=ARTIFACTS) as temporary:
            root = Path(temporary)
            source, output = root / "effects.md", root / "effects.json"
            source.write_text(self.row_change(5, '{"damage":2.75}'), encoding="utf-8")
            output.write_text(json.dumps(self.baseline, ensure_ascii=False), encoding="utf-8")
            before = (output.read_bytes(), output.stat().st_mtime_ns)
            args = ["--source", str(source), "--output", str(output)]
            self.assertEqual(builder.main(args + ["--check"]), 1)
            self.assertEqual((output.read_bytes(), output.stat().st_mtime_ns), before)
            self.assertEqual(builder.main(args), 0)
            self.assertEqual(builder.main(args + ["--check"]), 0)
            self.assertEqual(json.loads(output.read_text(encoding="utf-8"))["series"][0]["levels"][0]["stats"]["damage"], 2.75)
        self.assertEqual(Path(builder.OUT_PATH).read_bytes(), runtime_bytes)


if __name__ == "__main__":
    unittest.main()
