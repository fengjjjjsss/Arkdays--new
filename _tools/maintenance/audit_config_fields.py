"""Audit every `config.<field>` access and every .tres property key against the
resource scripts that actually declare them.

Motivated by a real soft-lock: resources/enemies/common/enemy.gd read `config.elite_death_sfx`,
but resources/enemies/enemy_config.gd never declared that field. In Godot the
invalid property access is a runtime error that ABORTS `_die()` before the
enemy is freed - the enemy never leaves the scene, `tree_exited` never fires,
the wave never clears, and the run soft-locks.

Two checks, both read-only:
  1. GDScript: every `config.NAME` / `config.get("NAME")` must exist on the
     config class that script is written against (enemy vs pickup).
  2. .tres:   every property key in the [resource] block must exist on the
     script class the file declares (plus a small known-benign allow-list).

Usage: python _tools/maintenance/audit_config_fields.py
Exit 0 = clean.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "resources" / "config"
SCENE = ROOT / "scene"

## Scripts where a bare `config.NAME` is an EnemyConfig (Enemy subclasses).
ENEMY_FAMILY = ["enemy.gd", "boss.gd", "skullshatterer.gd", "reunion_enemy.gd", "enemy_ranged.gd"]
## Scripts where a bare `config.NAME` is a PickupConfig.
PICKUP_FAMILY = ["pickup.gd", "player.gd"]
## Scripts that touch both classes through a qualifier (`enemy.config.X` / `pickup.config.X`).
MIXED_SCRIPTS = ["ai_controller.gd", "wave_spawner.gd", "dev_menu.gd", "player.gd"]

# Property keys that are legitimate in .tres but are not @export fields.
TRES_ALLOW = {"script", "metadata/_custom_type_script", "resource_local_to_scene",
              "resource_name", "resource_path"}

failures: list[str] = []
checks = 0


def check(cond: bool, msg: str) -> None:
    global checks
    checks += 1
    if not cond:
        failures.append(msg)


def find_script(script: str) -> Path:
    matches = list((ROOT / "scene").rglob(script)) + list((ROOT / "resources").rglob(script))
    if len(matches) != 1:
        raise ValueError("Expected one production script for %s, found %d" % (script, len(matches)))
    return matches[0]


def declared_fields(script: str) -> set[str]:
    text = find_script(script).read_text(encoding="utf-8")
    fields = set(re.findall(r"^@export(?:_range\([^)]*\))?\s+var\s+([A-Za-z_][A-Za-z0-9_]*)", text, re.M))
    # `@export var x: Array[PickupConfig] = [...]` spans lines; the regex above covers
    # the `var name` part, so nothing extra is needed.
    return fields | {"resource_path", "resource_name", "resource_local_to_scene"}


def audit_script(script: str, fields: set[str], label: str) -> None:
    path = find_script(script)
    text = path.read_text(encoding="utf-8")
    # `config.get(...)` / `config.duplicate()` are method calls, not properties.
    # Filter on the character after the match: a lookahead would backtrack and
    # report `config.ge` for `config.get(...)`.
    for name in sorted(_property_accesses(text, r"(?<![\w.])config\.")):
        check(name in fields, "%s reads config.%s which %s does not declare (%s)"
              % (script, name, label, "MISSING FIELD"))
    for name in sorted(set(re.findall(r'(?<![\w.])config\.get\(\s*&?"([A-Za-z_][A-Za-z0-9_]*)"', text))):
        check(name in fields, "%s reads config.get(\"%s\") which %s does not declare"
              % (script, name, label))


## Names accessed as `prefix.name` that are properties, not method calls.
def _property_accesses(text: str, prefix: str) -> set[str]:
    found: set[str] = set()
    for match in re.finditer(prefix + r"([A-Za-z_][A-Za-z0-9_]*)", text):
        following: str = text[match.end():match.end() + 1]
        if following != "(":
            found.add(match.group(1))
    return found


## Qualified accesses (`enemy.config.X` / `pickup.config.X`) are class-exact even in
## mixed scripts, so they get their own pass.
def audit_qualified(script: str, enemy_fields: set[str], pickup_fields: set[str]) -> None:
    path = find_script(script)
    text = path.read_text(encoding="utf-8")
    for receiver in ("enemy", "guard", "boss", "source", "pickup", "item"):
        for name in sorted(_property_accesses(text, receiver + r"\.config\.")):
            if receiver in ("enemy", "guard", "boss", "source"):
                check(name in enemy_fields,
                      "%s reads %s.config.%s which EnemyConfig does not declare" % (script, receiver, name))
            else:
                check(name in pickup_fields,
                      "%s reads %s.config.%s which PickupConfig does not declare" % (script, receiver, name))


def audit_tres() -> None:
    class_fields = {
        "EnemyConfig": declared_fields("enemy_config.gd"),
        "PickupConfig": declared_fields("pickup_config.gd"),
        "WaveConfig": declared_fields("wave_config.gd"),
        "SpawnGroup": declared_fields("spawn_group.gd"),
        "SpawnEntry": declared_fields("spawn_entry.gd"),
        "LevelConfig": declared_fields("level_config.gd"),
    }
    for path in sorted((ROOT / "resources").rglob("*.tres")):
        text = path.read_text(encoding="utf-8")
        klass = re.search(r'script_class="([A-Za-z]+)"', text)
        if klass is None or klass.group(1) not in class_fields:
            continue
        fields = class_fields[klass.group(1)]
        body = text.split("[resource]", 1)[-1]
        for line in body.splitlines():
            if " = " not in line or line.startswith("["):
                continue
            key = line.split(" = ", 1)[0].strip()
            if key in TRES_ALLOW:
                continue
            check(key in fields, "%s sets %s which %s does not declare"
                  % (path.name, key, klass.group(1)))


def main() -> int:
    enemy_fields = declared_fields("enemy_config.gd")
    pickup_fields = declared_fields("pickup_config.gd")
    print("EnemyConfig fields (%d): %s" % (len(enemy_fields), ", ".join(sorted(enemy_fields))))
    print("PickupConfig fields (%d): %s" % (len(pickup_fields), ", ".join(sorted(pickup_fields))))
    for script in ENEMY_FAMILY:
        audit_script(script, enemy_fields, "EnemyConfig")
    for script in PICKUP_FAMILY:
        audit_script(script, pickup_fields, "PickupConfig")
    for script in MIXED_SCRIPTS:
        audit_qualified(script, enemy_fields, pickup_fields)
    audit_tres()

    if failures:
        print("\nCONFIG_FIELD_AUDIT_FAIL: checks=%d failures=%d" % (checks, len(failures)))
        for item in failures:
            print("  FAIL: %s" % item)
        raise SystemExit(1)
    print("\nCONFIG_FIELD_AUDIT_PASS: checks=%d failures=0" % checks)
    raise SystemExit(0)


if __name__ == "__main__":
    raise SystemExit(main())
