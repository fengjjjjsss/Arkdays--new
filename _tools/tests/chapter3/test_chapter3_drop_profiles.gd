## ===== Native resource drop audit and deterministic compatibility regression =====
extends SceneTree

const REPORT_PATH: String = "res://.godot/chapter3_drop_runtime.json"
var _checks: int = 0
var _failures: int = 0

## Delay script/resource loading until autoloads, including GameState, exist.
func _initialize() -> void:
	_run.call_deferred()

## Keep failed assertions in both the engine log and exported report.
func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("CH3_DROP_PROFILE_FAIL: " + label)

## Load actual .tres resources instead of parsing source assignments.
func _resource(path: String) -> Resource:
	var resource: Resource = ResourceLoader.load(path)
	_check(resource != null, "native resource loads: " + path)
	return resource

## Build a safe private two-candidate config without changing loaded shared resources.
func _set_pool(config: Resource, first: Resource, second: Resource, weights: Array[float]) -> void:
	var pool: Array = config.get("pickup_drop_configs")
	pool.clear()
	pool.append(first)
	pool.append(second)
	config.set("pickup_drop_weights", weights)

## Only one positive candidate makes weighted selection deterministic for every random roll.
func _test_weight_selection(enemy: Node, config_script: Script) -> void:
	var pickup_script: Script = ResourceLoader.load("res://resources/pickups/pickup_config.gd") as Script
	var excluded: Resource = pickup_script.new() as Resource
	var selected: Resource = pickup_script.new() as Resource
	excluded.set("drop_weight", 9.0)
	selected.set("drop_weight", 4.0)
	var config: Resource = config_script.new() as Resource
	enemy.set("config", config)
	_set_pool(config, excluded, selected, [0.0, 3.0])
	_check(is_zero_approx(float(enemy.call("_drop_weight_at", 0))), "aligned zero override excludes otherwise-positive shared item")
	for index: int in range(4):
		_check(enemy.call("_roll_drop_config") == selected, "only positive override is selected, sample %d" % index)
	config.set("pickup_drop_weights", [0.0, 0.0] as Array[float])
	_check(enemy.call("_roll_drop_config") == null, "all-zero overrides produce no drop")
	excluded.set("drop_weight", 0.0)
	config.set("pickup_drop_weights", [] as Array[float])
	_check(is_zero_approx(float(enemy.call("_drop_weight_at", 0))) and is_equal_approx(float(enemy.call("_drop_weight_at", 1)), 4.0), "empty override preserves legacy resource weights")
	_check(enemy.call("_roll_drop_config") == selected, "legacy pool ignores zero candidate deterministically")
	config.set("pickup_drop_weights", [77.0] as Array[float])
	_check(is_zero_approx(float(enemy.call("_drop_weight_at", 0))) and is_equal_approx(float(enemy.call("_drop_weight_at", 1)), 4.0), "misaligned override falls back to shared legacy weights")
	_check(enemy.call("_roll_drop_config") == selected, "misaligned override cannot leak its unrelated first weight")
	config.set("pickup_drop_weights", [-2.0, 3.0] as Array[float])
	_check(enemy.call("_roll_drop_config") == selected, "negative override is clamped to zero")
	var pool: Array = config.get("pickup_drop_configs")
	pool.clear()
	_check(enemy.call("_roll_drop_config") == null, "empty pool produces no drop")

## Verify chapter-one equipment and solo-to-squad carry with actual W methods.
func _test_w_equipment() -> void:
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	## 新设计（用户口径）：小丑盒子不再随新局/进第二章自动解锁，而是"惊喜I"决定
	_check(not bool(gs.get("w_bomb_unlocked")), "new run does NOT equip the clown box before 惊喜I")
	_check(bool(gs.call("grant_effect", "w_surprise")), "惊喜I 可授予")
	_check(bool(gs.get("w_bomb_unlocked")), "惊喜I 解锁小丑盒子")
	gs.call("capture_room_checkpoint", 3.0, 0)
	gs.set("role_effect_levels", {})
	gs.call("restore_room_checkpoint")
	_check(bool(gs.get("w_bomb_unlocked")), "重试后效果集合只增不减，盒子仍然可用")
	gs.call("save_player_state", 2.0, 1, {"bomb_cells": 1, "bomb_recharge_left": 2.25})
	var w: Variant = (ResourceLoader.load("res://scene/player.tscn") as PackedScene).instantiate()
	w.set_script(ResourceLoader.load("res://scene/actors/squad_actor.gd"))
	w.set("role_id", "w")
	var fixture: Node2D = Node2D.new()
	root.add_child(fixture)
	current_scene = fixture
	fixture.add_child(w)
	w.set_physics_process(false)
	_check(bool(gs.call("restore_squad_member", w)), "first recruited W restores solo fallback state")
	_check(w.bomb_cells == 1 and is_equal_approx(w.bomb_recharge_left, 2.25), "solo-to-squad fallback preserves real W stock and partial recharge")
	_check(is_equal_approx(w.current_hp, 2.0) and w.shield_cells == 1, "solo fallback also preserves health and shield")
	w.free()
	fixture.free()
	gs.call("reset_run")

## Read the enemy script's guaranteed bundle list without treating Boss as a single roll.
func _bundle_paths(scene_path: String) -> Array:
	if scene_path != "res://resources/enemies/common/enemy_boss.tscn":
		return []
	var boss_script: Script = ResourceLoader.load("res://resources/enemies/common/boss.gd") as Script
	if boss_script == null:
		return []
	return boss_script.get_script_constant_map().get("ALL_PICKUPS", [])

## Export every roster enemy's actual runtime selection probabilities and original weights.
func _run() -> void:
	var document: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://docs/chapter3_design.json"))
	_check(document is Dictionary, "chapter-three JSON parses")
	if not document is Dictionary:
		quit(1)
		return
	var enemy_script: Script = ResourceLoader.load("res://resources/enemies/common/enemy.gd") as Script
	var config_script: Script = ResourceLoader.load("res://resources/enemies/enemy_config.gd") as Script
	var enemy: Node = enemy_script.new() as Node
	var entries: Array[Dictionary] = []
	var profiles: Dictionary = {}
	var signatures: Dictionary = {}
	var new_units: int = 0
	for raw: Variant in document.get("enemy_roster", []):
		var record: Dictionary = raw as Dictionary
		var config_path: String = str(record.get("config", ""))
		var config: Resource = _resource(config_path)
		if config == null:
			continue
		enemy.set("config", config)
		var pool: Array = config.get("pickup_drop_configs")
		var authored_weights: Array = config.get("pickup_drop_weights")
		var effective: Array[float] = []
		var total: float = 0.0
		for index: int in range(pool.size()):
			var weight: float = float(enemy.call("_drop_weight_at", index))
			effective.append(weight)
			total += weight
		var chance: float = float(config.get("pickup_drop_chance"))
		_check(chance >= 0.0 and chance <= 1.0, "valid configured drop chance: " + config_path)
		var items: Array[Dictionary] = []
		var names: Array[String] = []
		for index: int in range(pool.size()):
			var item: Resource = pool[index] as Resource
			_check(item != null, "non-null configured drop: " + config_path)
			if item == null:
				continue
			names.append(item.resource_path)
			var conditional: float = effective[index] / total if total > 0.0 else 0.0
			items.append({"config": item.resource_path, "display_name": item.get("display_name"),
				"pickup_type": item.get("pickup_type"), "weight": effective[index],
				"shared_weight": item.get("drop_weight"), "conditional_probability": conditional,
				"probability_per_kill": chance * conditional})
		var entry: Dictionary = {"key": record.get("key"), "config": config_path,
			"scene": record.get("scene"), "display_name": config.get("display_name"),
			"mode": "weighted_one", "drop_chance": chance, "weight_source": "override" if authored_weights.size() == pool.size() else "legacy_shared",
			"authored_weights": authored_weights, "weight_total": total, "items": items}
		var bundle: Array = _bundle_paths(str(record.get("scene", "")))
		if not bundle.is_empty():
			entry["configured_single_roll"] = {"drop_chance": chance, "items": items}
			entry["mode"] = "guaranteed_bundle"
			entry["drop_chance"] = 1.0
			var bundle_items: Array[Dictionary] = []
			for path: String in bundle:
				var bundled: Resource = _resource(path)
				if bundled != null:
					bundle_items.append({"config": path, "display_name": bundled.get("display_name"), "pickup_type": bundled.get("pickup_type"), "weight": null, "conditional_probability": 1.0, "probability_per_kill": 1.0})
			entry["items"] = bundle_items
			entry["weight_source"] = "boss_script_ALL_PICKUPS"
			entry["weight_total"] = null
			_check(bundle_items.size() == bundle.size(), "all guaranteed Boss bundle resources load")
		var profile_items: Dictionary = {}
		for item: Dictionary in entry["items"]:
			var item_key: String = str(item["config"]).get_file().get_basename()
			profile_items[item_key] = 1.0 if entry["mode"] == "guaranteed_bundle" else item["weight"]
		profiles[str(record["key"])] = {"chance": entry["drop_chance"], "items": profile_items, "mode": entry["mode"]}
		var basename: String = config_path.get_file().get_basename()
		if (basename.begins_with("enemy_sarkaz_") or basename.begins_with("enemy_drone_")) and basename != "enemy_sarkaz_centurion":
			new_units += 1
			_check(pool.size() == 3, "new enemy has three-item exclusive pool: " + basename)
			_check(authored_weights.size() == pool.size(), "new enemy authors aligned per-type weights: " + basename)
			for weight: float in effective:
				_check(weight > 0.0, "new enemy pool has positive explicit weight: " + basename)
			names.sort()
			var signature: String = ",".join(names)
			_check(not signatures.has(signature), "new enemy pool differs from other new enemy types: " + basename)
			signatures[signature] = basename
		if basename == "enemy_sarkaz_centurion":
			_check(chance == 0.0 and pool.is_empty(), "resident boss supply comes from aftershock squads")
		entries.append(entry)
	_check(new_units == 9, "roster includes all nine new exclusive drop profiles")
	_test_weight_selection(enemy, config_script)
	_test_w_equipment()
	enemy.free()
	var report: Dictionary = {"schema_version": 1, "source": "Godot native ResourceLoader and Enemy._drop_weight_at",
		"profiles": profiles,
		"roster": "res://docs/chapter3_design.json:enemy_roster", "enemy_count": entries.size(),
		"checks": _checks, "failures": _failures, "enemies": entries}
	var file: FileAccess = FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	_check(file != null, "runtime drop report is writable")
	if file != null:
		report["checks"] = _checks
		report["failures"] = _failures
		file.store_string(JSON.stringify(report, "\t") + "\n")
		file.close()
	print("CH3_DROP_PROFILES_%s checks=%d failures=%d report=%s" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures, REPORT_PATH])
	quit(0 if _failures == 0 else 1)
