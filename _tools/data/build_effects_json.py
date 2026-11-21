#!/usr/bin/env python3
"""Compile docs/effects.md into the runtime registry. --check never writes."""
import argparse
import json
import math
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DOC_PATH = os.path.join(ROOT, "docs", "effects.md")
OUT_PATH = os.path.join(ROOT, "resources", "config", "effects", "effects.json")
KINDS = {"numeric", "core", "mechanic", "single"}
STANDARD_POOL_TYPES = ["growth", "build"]
STAGES = ["chapter1", "chapter2", "trio_joined", "trio_mid", "late", "final"]
STAGE_INDEX = {name: i + 1 for i, name in enumerate(STAGES)}


def read_doc():
    with open(DOC_PATH, encoding="utf-8") as handle:
        return handle.read()


def rarity_min_stage(rarity):
    return 5 if rarity >= 4 else 4 if rarity == 3 else 1


def special_pool_member(kind, rarity):
    return rarity >= 4 or kind != "numeric"


def pool_types_for(kind, rarity):
    return STANDARD_POOL_TYPES + (["high_build"] if special_pool_member(kind, rarity) else [])


def table_rows(text, heading, width):
    block = text.split(heading + "\n", 1)[1].split("\n## ", 1)[0]
    rows = []
    for line in block.splitlines():
        if not line.startswith("|"):
            continue
        cells = [part.strip().replace("&#124;", "|") for part in line.strip().strip("|").split("|")]
        if len(cells) != width:
            raise ValueError("table column count: " + line)
        rows.append(cells)
    if len(rows) < 2:
        raise ValueError("missing table: " + heading)
    return rows[2:]


def object_cell(value):
    result = json.loads(value)
    if not isinstance(result, dict):
        raise ValueError("expected JSON object: " + value)
    return result


def compile_table(text):
    match = re.search(r"```json\s*\n(.*?)\n```", text, re.S)
    if not match:
        raise ValueError("missing metadata JSON")
    document = object_cell(match.group(1))
    if "series" in document:
        raise ValueError("metadata cannot contain series")
    defaults = document.pop("series_defaults", {})
    if not isinstance(defaults, dict):
        raise ValueError("series_defaults must be a JSON object")
    series = {}
    for sid, role, name, requires, extra in table_rows(text, "## 系列表", 5):
        if sid in series:
            raise ValueError("duplicate series: " + sid)
        item = {**defaults, **object_cell(extra)}
        if set(item) & {"series_id", "character", "name", "requires", "levels", "allowed_pool_types"}:
            raise ValueError("reserved series fields: " + sid)
        item.update(series_id=sid, character=role, name=name, levels=[])
        needs = object_cell(requires)
        if needs:
            item["requires"] = needs
        series[sid] = item
    for sid, number, name, rarity, description, stats, enabled, extra in table_rows(text, "## 效果表", 8):
        if sid not in series:
            raise ValueError("unknown series: " + sid)
        level, rarity = int(number), int(rarity)
        switch = json.loads(enabled)
        if type(switch) is not bool:
            raise ValueError("enabled must be true/false: " + sid)
        options = object_cell(extra)
        if set(options) - {"short_description", "min_stage", "min_chapter", "min_crisis", "allowed_pool_types"}:
            raise ValueError("unsupported level extension: " + sid)
        if "min_crisis" in options and (type(options["min_crisis"]) is not int or not 0 <= options["min_crisis"] <= 5):
            raise ValueError("min_crisis must be an integer 0-5: " + sid)
        item = dict(level=level, rarity=rarity, display=name, description=description,
                    short_description=description.split("；", 1)[0], min_stage=rarity_min_stage(rarity),
                    pool_enabled=switch, allowed_pool_types=pool_types_for(series[sid]["kind"], rarity),
                    stats=object_cell(stats))
        item.update(options)
        series[sid]["levels"].append(item)
    for item in series.values():
        item["allowed_pool_types"] = sorted({pool for level in item["levels"] for pool in level["allowed_pool_types"]})
    document["series"] = list(series.values())
    problems = []
    check_document(document, None, None, problems)
    if problems:
        raise ValueError("; ".join(problems))
    return document


def parse_effect_tables(text):
    document = compile_table(text)
    result = {role: [] for role in document["characters"]}
    for series in document["series"]:
        result[series["character"]].extend((level["display"], level["description"], level["rarity"]) for level in series["levels"])
    return result


def parse_lv4_table(text):
    return {role: [name for name, _, rarity in rows if rarity == 4] for role, rows in parse_effect_tables(text).items()}


def build_document():
    text = read_doc()
    return compile_table(text), parse_effect_tables(text), parse_lv4_table(text)


def check_document(document, parsed, lv4_reference, problems):
    totals, counts, lv4 = {}, {}, {}
    known = {item["series_id"]: item for item in document.get("series", [])}
    if len(known) != len(document.get("series", [])):
        problems.append("duplicate series id")
    stats_vocab = set(document.get("_schema", {}).get("stat_keys", []))
    for sid, item in known.items():
        role = item.get("character")
        levels = item.get("levels", [])
        numbers = [level["level"] for level in levels]
        counts[role] = counts.get(role, 0) + 1
        if not re.fullmatch(r"[a-z][a-z0-9_]*", sid) or role not in document.get("characters", []):
            problems.append("invalid series identity: " + sid)
        if item.get("kind") not in KINDS or not item.get("name"):
            problems.append("invalid series kind/name: " + sid)
        if not levels or numbers != sorted(set(numbers)) or any(type(n) is not int or n < 1 for n in numbers):
            problems.append("invalid/duplicate level numbers: " + sid)
        direct = item.get("max_direct_drop_level", 0)
        if type(direct) is not int or direct < 1:
            problems.append("invalid direct drop limit: " + sid)
        battle_direct = item.get("battle_max_direct_drop_level", direct)
        if type(battle_direct) is not int or battle_direct < 1:
            problems.append("invalid battle direct drop limit: " + sid)
        if "min_chapter" in item and (type(item["min_chapter"]) is not int or item["min_chapter"] < 1):
            problems.append("invalid series chapter: " + sid)
        if "min_layer" in item and (type(item["min_layer"]) is not int or not 1 <= item["min_layer"] <= 5):
            problems.append("invalid series layer: " + sid)
        weight = item.get("base_weight", 0)
        if type(weight) not in (int, float) or not math.isfinite(weight) or weight <= 0:
            problems.append("invalid series weight: " + sid)
        for need, minimum in item.get("requires", {}).items():
            if need == sid or need not in known or type(minimum) is not int or minimum not in [l["level"] for l in known.get(need, {}).get("levels", [])]:
                problems.append("invalid prerequisite: " + sid + " -> " + need)
            elif known[need]["character"] != role:
                problems.append("cross-character prerequisite: " + sid)
        for level in levels:
            rarity = level["rarity"]
            if type(rarity) is not int or rarity not in range(1, 5):
                problems.append("invalid rarity: " + sid)
            if not level.get("display") or not level.get("description"):
                problems.append("empty name/description: " + sid)
            if type(level.get("pool_enabled")) is not bool:
                problems.append("invalid enabled switch: " + sid)
            if type(level.get("min_stage")) is not int or level["min_stage"] not in range(1, 7):
                problems.append("invalid stage: " + sid)
            if "min_chapter" in level and (type(level["min_chapter"]) is not int or level["min_chapter"] < 1):
                problems.append("invalid level chapter: " + sid)
            if set(level.get("allowed_pool_types", [])) - {"growth", "build", "high_build"}:
                problems.append("unknown pool: " + sid)
            for key, value in level.get("stats", {}).items():
                if key not in stats_vocab or type(value) not in (int, float) or not math.isfinite(value):
                    problems.append("invalid stat: " + sid + "." + key)
            totals[role] = totals.get(role, 0) + 1
            if rarity == 4:
                lv4.setdefault(role, []).append(level["display"])
    visiting, visited = set(), set()
    def visit(sid):
        if sid in visiting:
            problems.append("prerequisite cycle: " + sid)
            return
        if sid in visited:
            return
        visiting.add(sid)
        for needed in known[sid].get("requires", {}):
            if needed in known:
                visit(needed)
        visiting.remove(sid)
        visited.add(sid)
    for sid in known:
        visit(sid)
    for stage, rates in document.get("rarity_rates", {}).items():
        if stage not in STAGE_INDEX or set(rates) != {"1", "2", "3", "4"} or any(type(v) not in (int, float) or v < 0 for v in rates.values()) or sum(rates.values()) != 100:
            problems.append("invalid rarity rates: " + stage)
    return totals, counts, lv4


def report(totals, series_counts, lv4_by_character):
    print("[OK] levels: %s (total %d); series: %s" % (totals, sum(totals.values()), series_counts))


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--source", default=DOC_PATH)
    parser.add_argument("--output", default=OUT_PATH)
    args = parser.parse_args(argv)
    try:
        with open(args.source, encoding="utf-8") as handle:
            document = compile_table(handle.read())
        problems = []
        report(*check_document(document, None, None, problems))
        if args.check:
            with open(args.output, encoding="utf-8") as handle:
                if json.load(handle) != document:
                    raise ValueError("effects.json differs from the generated table")
        else:
            os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
            with open(args.output, "w", encoding="utf-8", newline="\n") as handle:
                json.dump(document, handle, ensure_ascii=False, indent=2)
                handle.write("\n")
    except (ValueError, OSError, KeyError, TypeError, IndexError) as error:
        print("[FAIL] " + str(error))
        return 1
    print("EFFECTS_JSON_PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
