"""Compile the authoritative Markdown collectible table to runtime JSON."""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "docs/collectibles.md"
OUTPUT = ROOT / "resources/config/collectibles.json"
FIELDS = ("collectible_id", "display_name", "rarity", "description", "effect_type",
          "effect_parameters", "enabled", "acquisition_pool", "min_chapter")


def reject_duplicates(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON key: {key}")
        result[key] = value
    return result


def decode(value):
    return json.loads(value, object_pairs_hook=reject_duplicates,
                      parse_constant=lambda value: (_ for _ in ()).throw(ValueError(value)))


def parse_document(text):
    """Read only the marked table and metadata; reject broken IDs/references."""
    metadata = text.split("<!-- collectible-metadata -->", 1)[1].split("```json", 1)[1].split("```", 1)[0]
    result = decode(metadata)
    if not isinstance(result, dict) or "collectibles" in result:
        raise ValueError("metadata must be an object without collectibles")
    table = text.split("<!-- collectible-table -->", 1)[1].split("<!-- /collectible-table -->", 1)[0]
    entries = []
    ids = set()
    for line in table.splitlines():
        line = line.strip()
        if not line:
            continue
        if not line.startswith("|") or not line.endswith("|"):
            raise ValueError(f"invalid collectible table line: {line[:80]}")
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if cells[0] == "ID" or all(set(cell) <= set("-:") for cell in cells):
            continue
        if len(cells) != 10:
            raise ValueError(f"expected 10 cells: {line[:80]}")
        item = {}
        for index, field in enumerate(FIELDS):
            cell = cells[index]
            if index in (7, 8) and cell == "—":
                continue
            item[field] = decode(cell) if index >= 5 else cell
        extra = decode(cells[9])
        if not isinstance(extra, dict) or set(extra) & set(FIELDS):
            raise ValueError("extra fields must be an object without table column keys")
        item.update(extra)
        identity = item["collectible_id"]
        if not identity or identity in ids:
            raise ValueError(f"empty or duplicate collectible ID: {identity}")
        if type(item["enabled"]) is not bool or not isinstance(item["effect_parameters"], dict):
            raise ValueError(f"invalid enabled/parameters: {identity}")
        if item["rarity"] not in result["rarity_weights"]:
            raise ValueError(f"unknown rarity: {identity}")
        if "min_crisis" in item and (type(item["min_crisis"]) is not int or not 0 <= item["min_crisis"] <= 5):
            raise ValueError(f"min_crisis must be an integer 0-5: {identity}")
        ids.add(identity)
        entries.append(item)
    if not entries:
        raise ValueError("empty collectible table")
    for boss, settings in result.get("boss_drops", {}).get("bosses", {}).items():
        for identity in settings.get("collectible_ids", []):
            if identity not in ids:
                raise ValueError(f"boss {boss} references missing collectible {identity}; update boss_drops too")
    result["collectibles"] = entries
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=SOURCE)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    parser.add_argument("--check", action="store_true", help="compare semantics without writing")
    args = parser.parse_args()
    try:
        result = parse_document(args.source.read_text(encoding="utf-8"))
        if args.check:
            if result != decode(args.output.read_text(encoding="utf-8")):
                raise ValueError("runtime JSON differs; review table then run build_collectibles_json.py")
            print(f"OK: {len(result['collectibles'])} collectible rows match runtime JSON")
        else:
            args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            print(f"Wrote {args.output}")
    except (ValueError, KeyError, IndexError, OSError) as error:
        parser.exit(1, f"collectible table error: {error}\n")


if __name__ == "__main__":
    main()
