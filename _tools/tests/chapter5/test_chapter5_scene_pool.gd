## ===== 第五层 P3—P5：4普通/4难/3高难共11图的真实场景、遭遇、出生、两种胜利与独立选路回归 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_scene_pool.gd
## 强制流程说明：本测试通过真实伤害结算击败敌人、以逐个士兵进门计数占门；不代表自然 AI 平衡。
extends SceneTree

const REGISTRY: String = "res://resources/config/chapter5_rooms.json"
## 设计文档第2节与第5节数字；size 是按图缩到 65%/75%/81.25%/85% 后的实际画布（见 _tools/data/chapter5_map_scaling.py）。
const TABLE: Dictionary = {
"c5_normal_1": {"size": Vector2i(52, 34), "blue": 7, "red": 2, "platforms": 6, "steel": 1, "sandstone": 1, "waves": 4, "actors": 73, "garrison": 27, "peaks": [15, 20, 17, 21]},
"c5_normal_2": {"size": Vector2i(51, 37), "blue": 7, "red": 1, "platforms": 7, "steel": 0, "sandstone": 1, "waves": 4, "actors": 69, "garrison": 19, "peaks": [14, 18, 20, 17]},
"c5_normal_3": {"size": Vector2i(52, 32), "blue": 6, "red": 2, "platforms": 6, "steel": 0, "sandstone": 0, "waves": 4, "actors": 61, "garrison": 15, "peaks": [11, 15, 16, 19]},
"c5_normal_4": {"size": Vector2i(65, 29), "blue": 7, "red": 1, "platforms": 7, "steel": 0, "sandstone": 1, "waves": 4, "actors": 69, "garrison": 19, "peaks": [15, 16, 20, 18]},
"c5_hard_1": {"size": Vector2i(58, 41), "blue": 8, "red": 2, "platforms": 8, "steel": 1, "sandstone": 1, "waves": 5, "actors": 106, "garrison": 24, "peaks": [20, 18, 21, 21, 26]},
"c5_hard_2": {"size": Vector2i(54, 33), "blue": 9, "red": 2, "platforms": 8, "steel": 2, "sandstone": 0, "waves": 5, "actors": 123, "garrison": 32, "peaks": [22, 20, 20, 24, 37]},
"c5_hard_3": {"size": Vector2i(47, 31), "blue": 8, "red": 2, "platforms": 7, "steel": 1, "sandstone": 0, "waves": 5, "actors": 113, "garrison": 23, "peaks": [16, 21, 19, 22, 35]},
"c5_hard_4": {"size": Vector2i(63, 41), "blue": 9, "red": 1, "platforms": 9, "steel": 1, "sandstone": 2, "waves": 5, "actors": 111, "garrison": 37, "peaks": [15, 21, 19, 21, 35]},
"c5_extreme_1": {"size": Vector2i(63, 42), "blue": 10, "red": 2, "platforms": 9, "steel": 2, "sandstone": 1, "waves": 5, "actors": 164, "garrison": 40, "peaks": [24, 29, 26, 47, 38]},
"c5_extreme_2": {"size": Vector2i(72, 28), "blue": 10, "red": 1, "platforms": 9, "steel": 1, "sandstone": 1, "waves": 6, "actors": 171, "garrison": 35, "peaks": [20, 23, 20, 19, 49, 40]},
"c5_extreme_3": {"size": Vector2i(62, 45), "blue": 12, "red": 2, "platforms": 10, "steel": 2, "sandstone": 2, "waves": 5, "actors": 168, "garrison": 46, "peaks": [24, 26, 29, 32, 57]}}
## 设计文档第2节按难度的池合计（预定波波数/演员、开场驻军、堡垒）与开局我方编队数。
const TIER_TOTALS: Dictionary = {"normal": {"maps": 4, "waves": 16, "actors": 272, "garrison": 80, "fortresses": 4},
"hard": {"maps": 4, "waves": 20, "actors": 453, "garrison": 116, "fortresses": 8},
"extreme": {"maps": 3, "waves": 16, "actors": 503, "garrison": 121, "fortresses": 9}}
## 设计文档第2节整池：11图、52波（每图删去1—2个中段波）、1228名预定波演员、317名开场驻军、21座堡垒、14名占位指挥官。
const POOL_TOTALS: Dictionary = {"maps": 11, "waves": 52, "actors": 1228, "garrison": 317, "fortresses": 21, "commanders": 14}
const COMMANDERS: Dictionary = {"normal": 1, "hard": 1, "extreme": 2} ## 每图占位指挥官（K，驻军或波次）。
var _commanders: int = 0 ## 实际遭遇资源里的 K 编队累计。
const INITIAL_SUPPORTS: Dictionary = {"normal": 4, "hard": 6, "extreme": 8}
var _tier_seen: Dictionary = {} ## 难度 -> 实际场景/遭遇累计的 maps/waves/actors/garrison/fortresses。
var _checks: int = 0
var _failures: int = 0
var _state: Node = null
var _spawned_actors: int = 0
var _clear_spawns: int = 0
var _routes_seen: Dictionary = {}
var _spawn_points: Dictionary = {} ## 编队 instance_id -> 入树（出生）瞬间的位置；_spawn_unit 先设 position 再入树。
var _spawn_log: Array = [] ## 本房出生流水：来源、完整 roster、出生点、出生时的波次索引。
var _note_battle: Node = null ## 记录出生流水用的战场。

## 等待 autoload。
func _initialize() -> void:
	_run.call_deferred()

## 断言。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CHAPTER5_POOL_FAIL: " + label)

## 逐图：静态核对 -> 清敌胜利 -> 全占门胜利。
func _run() -> void:
	_state = root.get_node("GameState")
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true})
	_test_registry()
	_test_preview_route()
	await _test_squad()
	var only: String = OS.get_environment("CHAPTER5_ONLY")
	for entry: Dictionary in _combat_rooms():
		if not only.is_empty() and not str(entry["id"]).contains(only):
			continue
		var room: Node2D = await _new_room(str(entry["scene_path"]))
		_test_static(room, entry)
		await _play(room, "clear")
		await _release(room)
		room = await _new_room(str(entry["scene_path"]))
		await _play(room, "occupation")
		await _release(room)
	_check(_routes_seen.size() == 11 or not only.is_empty(), "eleven maps carry eleven distinct tactical route sets")
	if only.is_empty():
		for tier: String in TIER_TOTALS:
			_check(_tier_seen.get(tier, {}) == TIER_TOTALS[tier], "%s pool totals %s match design section 2 %s" % [tier, str(_tier_seen.get(tier, {})), str(TIER_TOTALS[tier])])
		var pool: Dictionary = {"maps": 0, "waves": 0, "actors": 0, "garrison": 0, "fortresses": 0, "commanders": _commanders}
		for tier: String in _tier_seen:
			for key: String in ["maps", "waves", "actors", "garrison", "fortresses"]:
				pool[key] = int(pool[key]) + int((_tier_seen[tier] as Dictionary)[key])
		_check(pool == POOL_TOTALS, "whole pool %s regenerated from runtime resources matches design section 2 %s" % [str(pool), str(POOL_TOTALS)])
		print("CHAPTER5_POOL_TOTALS: " + str(pool))
	Engine.time_scale = 1.0
	var audio_manager: Node = root.get_node("AudioManager")
	audio_manager.call("stop_bgm")
	## 收尾时把整棵树里的播放器（含2D音效）都停下并清空流，避免最后几帧刚响的爆炸声/BGM 在退出时仍被引用。
	for index: int in range(6):
		for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false) + root.find_children("*", "AudioStreamPlayer2D", true, false):
			audio.call("stop")
			audio.set("stream", null)
		await process_frame
	print("CHAPTER5_POOL_RESULT: checks=%d failures=%d spawned_actors=%d clear_spawns=%d" % [_checks, _failures, _spawned_actors, _clear_spawns])
	quit(0 if _failures == 0 else 1)

## 注册表中的战斗池（普通/难/高难）；正式路线的初始房、Boss、商店、奖励与事件房另行登记。
func _combat_rooms() -> Array:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY))
	var result: Array = []
	for entry: Dictionary in registry["rooms"]:
		if str(entry["tier"]) in ["normal", "hard", "extreme"]:
			result.append(entry)
	return result

## 注册表：4张普通图＋4张难图，ID 带 c5_ 前缀，不与第四层同名图冲突；文档代号表与运行时目录一致。
func _test_registry() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY))
	for entry: Dictionary in registry["rooms"]:
		_check(str(entry["id"]).begins_with("c5_") and ResourceLoader.exists(str(entry["scene_path"])), str(entry["id"]) + " route room scene exists")
		_check(FileAccess.get_file_as_bytes(str(entry["scene_path"])).size() < 60 * 1024, str(entry["scene_path"]) + " scene text stays under 60 KB")
	var rooms: Array = _combat_rooms()
	_check(rooms.size() == 11, "P5 pool registers four normal, four hard and three extreme maps")
	var tiers: Dictionary = {}
	for entry: Dictionary in rooms:
		var expected_tier: String = str(entry["id"]).trim_prefix("c5_").get_slice("_", 0)
		tiers[expected_tier] = int(tiers.get(expected_tier, 0)) + 1
		_check(str(entry["id"]).begins_with("c5_") and str(entry["tier"]) == expected_tier, str(entry["id"]) + " scoped id and %s tier" % expected_tier)
		var encounter: Resource = load(str(entry["encounter_path"]))
		_check(encounter != null and str(encounter.get("tier")) == expected_tier, str(entry["id"]) + " encounter tier drives the floor 5 budget")
		for suffix: String in ["", "_ground", "_ground_tail"]:
			var text_path: String = str(entry["scene_path"]).trim_suffix(".tscn") + suffix + ".tscn"
			if suffix.is_empty() or FileAccess.file_exists(text_path):
				_check(FileAccess.get_file_as_bytes(text_path).size() < 60 * 1024, text_path + " scene text stays under 60 KB")
		_check(ResourceLoader.exists(str(entry["scene_path"])) and ResourceLoader.exists(str(entry["encounter_path"])), str(entry["id"]) + " scene and encounter exist")
	_check(tiers == {"normal": 4, "hard": 4, "extreme": 3}, "registry tiers 4 normal / 4 hard / 3 extreme " + str(tiers))
	var bake: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../_artifacts/chapter5_maps/bake_input.json").simplify_path()))
	if bake is Array and not (bake as Array).is_empty():
		var codes: Dictionary = (bake as Array)[0]["codes"]
		_check(codes == (load("res://resources/config/chapter5_unit_catalog.gd") as Script).get("CODES"), "design-tool code table equals the runtime catalog")

## 第五层独立选路（测试性质）：显式路径串 普通→难→高难 逐档只给未走图并在走完后回开始界面；
## 默认选路按 普通→难→高难 推进、永不重复，11图走完回开始界面；F1/F6 直达的图另起新路线。
func _test_preview_route() -> void:
	var route: Script = load("res://scene/chapter5/chapter5_preview_route.gd") as Script
	var tiers: Dictionary = {}
	for entry: Variant in route.call("rooms"):
		tiers[str((entry as Dictionary)["id"])] = str((entry as Dictionary)["tier"])
	route.call("set_plan", ["c5_normal_2", "hard", "extreme"])
	route.call("enter", "c5_normal_2")
	var chain: Array[String] = ["c5_normal_2"]
	for step: String in ["hard", "extreme"]:
		var options: Array = route.call("choices", chain.back()) as Array
		_check(options.size() == 2 and options.all(func(o: Dictionary) -> bool: return tiers.get(str(o["id"]), "") == step and not chain.has(str(o["id"]))),
			"explicit plan offers two unvisited %s maps after %s" % [step, chain.back()])
		_check(options == route.call("choices", chain.back()), "same route state yields the same exits (configure == take_exit)")
		chain.append(str((options[1] as Dictionary)["id"]))
		route.call("enter", chain.back())
		route.call("enter", chain.back())
		_check((route.call("state") as Dictionary)["visited"] == chain, "retrying the same map does not double-count the route")
	## 中断局存档→重启→继续：已走图与路径串原样恢复；新局（reset_run，含切档开新局）清空。
	var saved: Dictionary = _state.call("export_run_state") as Dictionary
	var before: Dictionary = (route.call("state") as Dictionary).duplicate(true)
	_state.call("reset_run")
	_check((_state.get("chapter5_route_state") as Dictionary).is_empty(), "reset_run (new run / another save slot) clears the Floor 5 route and its plan")
	_check(bool(_state.call("import_run_state", saved)), "run save with the Floor 5 route imports")
	_check(route.call("state") == before and (before["visited"] as Array) == chain and (before["plan"] as Array).size() == 3, "continuing a saved run restores visited maps and the explicit plan " + str(route.call("state")))
	route.call("enter", chain.back())
	_check((route.call("state") as Dictionary)["visited"] == chain, "re-entering the checkpoint room after continue does not double-count it")
	var last: Array = route.call("choices", chain.back()) as Array
	_check(last.size() == 1 and str((last[0] as Dictionary)["id"]) == "return_title", "explicit normal -> hard -> extreme chain ends at the title screen")
	route.call("clear")
	route.call("enter", "c5_normal_1")
	var visited: Array[String] = ["c5_normal_1"]
	var previous_tier: String = "normal"
	for step: int in range(10):
		var options: Array = route.call("choices", visited.back()) as Array
		_check(not options.is_empty() and str((options[0] as Dictionary)["id"]) != "return_title", "default route still offers unvisited maps at step %d" % step)
		var next: String = str((options[0] as Dictionary)["id"])
		_check(not visited.has(next) and tiers.has(next), "default route never repeats a map (%s)" % next)
		var order: Dictionary = {"normal": 0, "hard": 1, "extreme": 2}
		_check(step >= 4 or int(order[tiers[next]]) >= int(order[previous_tier]), "default route advances normal -> hard -> extreme before backfilling (%s)" % next)
		previous_tier = str(tiers[next])
		visited.append(next)
		route.call("enter", next)
	_check(visited.size() == 11, "default route walks all eleven maps without repeats")
	var done: Array = route.call("choices", visited.back()) as Array
	_check(done.size() == 1 and str((done[0] as Dictionary)["id"]) == "return_title", "after all eleven maps the route returns to the title")
	route.call("enter", "c5_hard_2")
	_check((route.call("state") as Dictionary)["visited"] == ["c5_hard_2"], "a map not offered by the previous exit (F1/F6 direct) starts a new route")
	route.call("clear")

## 第五层三人小队：普通图与高难图都装上 MainlineSquad、W/弑君者/碎骨三人，可切人；
## 换到下一张第五层图时（同一局，不重置）队伍与当前主控沿用。
func _test_squad() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY))
	var paths: Dictionary = {}
	for entry: Dictionary in registry["rooms"]:
		paths[str(entry["id"])] = str(entry["scene_path"])
	var expected_role: String = ""
	for step: int in range(2):
		var id: String = "c5_normal_1" if step == 0 else "c5_extreme_1"
		var room: Node2D = await _new_room(paths[id], step == 0)
		var squad: Node = room.get_node_or_null("MainlineSquad")
		_check(squad != null and bool(squad.get("active")), id + " installs the three-person mainline squad")
		if squad == null:
			await _release(room)
			continue
		for frame: int in range(600):
			if not bool(squad.get("cinematic")):
				break
			await process_frame
		var members: Array = squad.get("members") as Array
		var roles: Array = members.map(func(m: Node) -> String: return str(m.get("role_id")))
		roles.sort()
		_check(roles == ["kingslayer", "skullshatterer", "w"] and get_nodes_in_group(&"player").size() == 3, id + " W / Kingslayer / Skullshatterer all present " + str(roles))
		if step == 1:
			_check(str(members[int(squad.get("controlled_index"))].get("role_id")) == expected_role, id + " controlled member carried over from the previous Floor 5 room (%s)" % expected_role)
		var before: String = str(members[int(squad.get("controlled_index"))].get("role_id"))
		squad.call("switch_control")
		var after: String = str(members[int(squad.get("controlled_index"))].get("role_id"))
		_check(after != before and str(_state.get("squad_controlled_role")) == str(_state.call("normalize_role", after)), id + " switching hands control to another member (%s -> %s)" % [before, after])
		expected_role = after
		squad.call("save_party")
		await _release(room)

## 实例化真实房间；全员无敌，避免队伍倒地打断流程。reset=false 表示同一局换到下一张图。
func _new_room(path: String, reset: bool = true) -> Node2D:
	if reset:
		_state.reset_run()
	_state.chapter4_route_state = {}
	var room: Node2D = (load(path) as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	for index: int in range(6):
		await physics_frame
	for member: Node in get_nodes_in_group(&"player"):
		member.set("dev_invincible", true)
	return room

## 释放房间并等延迟删除完成。
func _release(room: Node) -> void:
	if room.get("loot_ui") != null:
		room.get("loot_ui").call("close_loot")
	Engine.time_scale = 1.0
	for index: int in range(20):
		await process_frame
	room.queue_free()
	await process_frame
	await process_frame

## 静态核对：尺寸、门、高台、堡垒、遭遇人数、可达性与插曲候选槽。
func _test_static(room: Node2D, entry: Dictionary) -> void:
	var id: String = str(entry["id"])
	var spec: Dictionary = TABLE[id]
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	var battle: Node = room.get_node("WaveSpawner")
	_check(str(room.get("room_id")) == id and bool(room.get("standalone_preview")), id + " standalone room identity")
	_check(ground.get_used_rect() == Rect2i(Vector2i.ZERO, spec["size"]) and room.get("map_size") == spec["size"], id + " saved canvas matches the design size")
	## 道具与角色同层按脚底 Y 排序（不再整层压住角色头部）；墙体有轮廓层把墙顶与相近色地面分开。
	var props: Node2D = room.get_node_or_null("Props") as Node2D
	var props_sorted: bool = props != null and props.y_sort_enabled and room.y_sort_enabled
	if props != null:
		for prop: Node in props.get_children():
			props_sorted = props_sorted and (prop as CanvasItem).z_index == 0
	_check(props_sorted, id + " props y-sort with actors at z 0")
	_check(room.get_node_or_null("WallEdges") != null and int(room.get("wall_edge_count")) > 0, id + " wall outline layer built (%d edges)" % int(room.get("wall_edge_count")))
	_check(int(battle.call("blue_count")) == int(spec["blue"]), id + " blue gate groups")
	_check((room.get("door_list") as Array).size() - int(battle.call("blue_count")) == int(spec["red"]), id + " initial red gate groups")
	var platforms: int = 0
	var kinds: Dictionary = {"steel": 0, "sandstone": 0}
	for child: Node in room.get_children():
		if child.is_in_group(&"tactical_platform"):
			platforms += 1
		if child.is_in_group(&"chapter5_fortress"):
			kinds[str((child.get("fortress_config") as Resource).get("fortress_kind"))] += 1
	_check(platforms == int(spec["platforms"]), id + " high-ground count")
	_check(int(kinds["steel"]) == int(spec["steel"]) and int(kinds["sandstone"]) == int(spec["sandstone"]), id + " steel/sandstone fortress counts")
	var encounter: Resource = room.get("encounter")
	var waves: Array = encounter.get("waves")
	_check(waves.size() == int(spec["waves"]), id + " wave count")
	var total: int = 0
	for index: int in range(waves.size()):
		var wave: Dictionary = waves[index]
		var count: int = 0
		for gate: Variant in wave["rosters"]:
			for roster: Variant in wave["rosters"][gate]:
				count += (roster as Array).size()
			_check(room.has_node(str(gate)), id + " wave gate %s is a real door" % str(gate))
			for template: Variant in wave["gates"][gate]:
				_check(not ((load("res://resources/config/chapter4_unit_catalog.gd") as Script).call("template", str(template)) as Dictionary).is_empty(), id + " template %s resolves" % str(template))
		_check(count == int(spec["peaks"][index]) and int(wave["hostile_count"]) == count, id + " wave %d actors %d" % [index + 1, count])
		total += count
	_check(total == int(spec["actors"]), id + " planned wave actors %d" % total)
	var garrison: int = 0
	for entry_g: Dictionary in encounter.get("garrisons"):
		garrison += (entry_g["roster"] as Array).size()
		_check(room.has_node(str(entry_g["gate"])), id + " garrison bound to a real gate")
	_check(garrison == int(spec["garrison"]), id + " garrison actors %d" % garrison)
	var tier: String = str(entry["tier"])
	var commanders: int = 0
	for entry_k: Dictionary in encounter.get("garrisons"):
		commanders += 1 if str(entry_k["template"]) == "c5_strong_group_commander6" else 0
	for wave_k: Variant in waves:
		for gate_k: Variant in (wave_k as Dictionary)["gates"]:
			commanders += ((wave_k as Dictionary)["gates"][gate_k] as Array).count("c5_strong_group_commander6")
	_check(commanders == int(COMMANDERS[tier]), id + " %d placeholder commanders (K) from garrison or waves, no stand-ins (%d)" % [int(COMMANDERS[tier]), commanders])
	_commanders += commanders
	_check((encounter.get("initial_supports") as Array).size() == int(INITIAL_SUPPORTS[tier]), id + " %d authored initial support points" % int(INITIAL_SUPPORTS[tier]))
	var interlude: Script = load("res://scene/systems/battle_interlude.gd") as Script
	var whitelist: Array = interlude.call("candidates_for", 5, id, tier) as Array
	_check(whitelist.size() == (encounter.get("interlude_candidates") as Array).size(), id + " every authored interlude slot is whitelisted exactly once")
	for candidate: Dictionary in encounter.get("interlude_candidates"):
		var gates: Array = (waves[int(candidate["wave"])] as Dictionary)["gates"][str(candidate["gate"])]
		_check(int(candidate["slot"]) < gates.size() and str(gates[int(candidate["slot"])]) == str(candidate["replaces"]), id + " interlude slot %s matches its base template" % str(candidate))
		var found: bool = false
		for row: Dictionary in whitelist:
			if int(row["wave"]) == int(candidate["wave"]) and str(row["gate"]) == str(candidate["gate"]) and int(row["slot"]) == int(candidate["slot"]) and str(row["replaces"]) == str(candidate["replaces"]) and str(row["theme"]) == str(candidate["interlude"]):
				found = true
				_check((interlude.call("validate_candidate", row) as Array).is_empty(), id + " whitelist row %s passes static validation" % str(row["id"]))
		_check(found, id + " authored interlude %s has its whitelist row" % str(candidate))
	var seen: Dictionary = _tier_seen.get(tier, {"maps": 0, "waves": 0, "actors": 0, "garrison": 0, "fortresses": 0})
	seen["maps"] = int(seen["maps"]) + 1
	seen["waves"] = int(seen["waves"]) + waves.size()
	seen["actors"] = int(seen["actors"]) + total
	seen["garrison"] = int(seen["garrison"]) + garrison
	seen["fortresses"] = int(seen["fortresses"]) + int(kinds["steel"]) + int(kinds["sandstone"])
	_tier_seen[tier] = seen
	var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").call("for_room", room) as RefCounted
	var grid: AStarGrid2D = routes.get("grid") as AStarGrid2D
	var start: Vector2i = ground.local_to_map(ground.to_local((room.get_node("Player") as Node2D).global_position))
	_check(not grid.is_point_solid(start), id + " player spawn walkable")
	for door: Node2D in room.get("door_list"):
		var cell: Vector2i = ground.local_to_map(ground.to_local(door.global_position))
		var spawn: Vector2i = ground.local_to_map(ground.to_local(door.global_position + (door.get("spawn_offset") as Vector2)))
		_check(not grid.is_point_solid(cell) and not grid.is_point_solid(spawn), id + " " + str(door.get("gate_id")) + " gate and spawn cells walkable")
		var path: Array[Vector2i] = grid.get_id_path(start, cell)
		_check(not path.is_empty() and path.back() == cell, id + " " + str(door.get("gate_id")) + " reachable from the player on the real route grid")
		if bool(door.get("initial_blue")):
			_check(str(door.get_meta(&"response_role", "")) in ["front", "flank", "deep"], id + " " + str(door.get("gate_id")) + " response_role authored")
	for marker: Node in room.get_node("Checkpoints").get_children():
		var cell: Vector2i = ground.local_to_map(ground.to_local((marker as Node2D).global_position))
		_check(not grid.is_point_solid(cell), id + " checkpoint " + str(marker.name) + " walkable")
	_check_blend(room, ground, id)
	_check_wreck_protection(room, id)
	_routes_seen[JSON.stringify(encounter.get("checkpoint_routes"))] = id
	_check(not (encounter.get("tactics_notes") as Dictionary).is_empty(), id + " tactical audit fields saved with the encounter")

## 出生保护：每座堡垒将来的残骸足迹（配置 wreck_footprint，中心下移 0.1×本体高）不得压到任何门出兵点（20px）、
## 堡垒卫队出口（12px＋卫队最大地面体型）或固定初始部署点（18px）——与 DestructibleWreck.overlaps_spawn_protection 同口径，
## 用实际场景节点与配置计算；堡垒射击为360°，地图只靠墙段与掩体控火，这里不再查“背面安全区”。
func _check_wreck_protection(room: Node2D, id: String) -> void:
	var zones: Array = []
	var catalog: Script = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	for door: Node2D in room.get("door_list"):
		zones.append([str(door.get("gate_id")) + " spawn", door.global_position + (door.get("spawn_offset") as Vector2), 20.0])
	var fortresses: Array = get_nodes_in_group(&"chapter5_fortress").filter(func(n: Node) -> bool: return room.is_ancestor_of(n))
	for fortress: Node2D in fortresses:
		var radius: float = 6.0
		for role: Variant in (fortress.get("fortress_config") as Resource).get("sortie_roster"):
			var actor: Resource = catalog.call("actor_config", str(role)) as Resource
			if actor != null and actor.get("is_air") != true:
				radius = maxf(radius, float(actor.get("collision_radius")))
		zones.append([str(fortress.get("fortress_id")) + " sortie exit", fortress.call("door_point") as Vector2, 12.0 + radius])
	for entry: Dictionary in (room.get("encounter") as Resource).get("initial_supports"):
		zones.append(["initial support", Vector2(float(entry["point"][0]), float(entry["point"][1])), 18.0])
	for fortress: Node2D in fortresses:
		var config: Resource = fortress.get("fortress_config") as Resource
		var size: Vector2 = config.get("wreck_footprint") as Vector2
		var center: Vector2 = fortress.global_position + Vector2(0, (config.get("footprint") as Vector2).y * 0.1)
		var area: Rect2 = Rect2(center - size * 0.5, size)
		var hits: Array = []
		for zone: Array in zones:
			var point: Vector2 = zone[1] as Vector2
			var nearest: Vector2 = Vector2(clampf(point.x, area.position.x, area.end.x), clampf(point.y, area.position.y, area.end.y))
			if nearest.distance_to(point) <= float(zone[2]):
				hits.append(str(zone[0]))
		_check(hits.is_empty(), id + " " + str(fortress.get("fortress_id")) + " future wreck stays out of spawn protection " + str(hits))

## 地面材质过渡：每条不同地面材质的正交交界，低优先级一侧都铺了来自高优先级材质的过渡格；过渡层无碰撞。
func _check_blend(room: Node2D, ground: TileMapLayer, id: String) -> void:
	var blend: Script = load("res://scene/chapter5/floor5_ground_blend.gd") as Script
	var priority: Dictionary = blend.get("PRIORITY")
	_check(int(room.get("ground_blend_cells")) > 0, id + " ground blend layer built")
	var missing: Array = []
	var seams: int = 0
	for cell: Vector2i in ground.get_used_cells():
		var own: String = str(blend.call("material_of", ground, cell))
		if own.is_empty():
			continue
		for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var other: String = str(blend.call("material_of", ground, cell + offset))
			if other.is_empty() or other == own or int(priority[other]) < int(priority[own]):
				continue
			seams += 1
			var layer: TileMapLayer = room.get_node_or_null("GroundBlend_" + other) as TileMapLayer
			if layer == null or layer.get_cell_source_id(cell) != 2:
				missing.append(cell)
	_check(missing.is_empty(), id + " every material seam (%d) carries a transition tile, missing %s" % [seams, str(missing.slice(0, 5))])
	for name: String in ["GroundBlend_sand", "GroundBlend_stone", "GroundBlend_road"]:
		var layer: TileMapLayer = room.get_node_or_null(name) as TileMapLayer
		_check(layer != null and not layer.collision_enabled and not layer.navigation_enabled, id + " " + name + " is display-only")

## 开战并逐波推进：每波实际出生、成员不嵌墙；最后按 mode 走清敌或全占门胜利。
func _play(room: Node2D, mode: String) -> void:
	var id: String = str(room.get("room_id"))
	var battle: Node = room.get_node("WaveSpawner")
	Engine.time_scale = 4.0
	_spawn_points.clear()
	_spawn_log.clear()
	_note_battle = battle
	room.child_entered_tree.connect(_note_spawn)
	battle.set("enabled", true)
	battle.set_process(true)
	if int(battle.get("_current_wave_index")) < 0:
		battle.call("_start_next_wave")
	await _frames(20)
	var garrisons: int = 0
	var initial: Array = []
	for unit: Node in battle.get("units"):
		if str(unit.get_meta(&"chapter5_source", "")) == "garrison":
			garrisons += 1
		if str(unit.get_meta(&"chapter5_source", "")) == "initial":
			initial.append(str(unit.get("template_id")))
	## 按出场流水（source_actors 在 _tag 时累计）核对部署，不按 20 帧后仍存活的编队数——
	## 期间交战与进门消耗会让存活数合法变少（审核#5）；存活数只作记录。
	var source_counts: Dictionary = battle.get("source_actors") as Dictionary
	var garrison_actors: int = 0
	for entry_g: Dictionary in room.get("encounter").get("garrisons"):
		garrison_actors += (entry_g["roster"] as Array).size()
	_check(int(source_counts.get("garrison", 0)) == garrison_actors, id + " every garrison actor spawned exactly once (%d/%d)" % [int(source_counts.get("garrison", 0)), garrison_actors])
	var tier: String = str(room.get("encounter").get("tier"))
	var support_actors: int = 0
	for template: Variant in (room.get("encounter").get("initial_supports") as Array).map(func(e: Dictionary) -> String: return str(e["template"])):
		support_actors += ((load("res://resources/config/chapter5_unit_catalog.gd") as Script).call("support_squad", str(template), 0)["roster"] as Array).size()
	_check(int(source_counts.get("initial", 0)) == support_actors, id + " %s map deployed %d initial support squads (%d/%d actors)" % [tier, int(INITIAL_SUPPORTS[tier]), int(source_counts.get("initial", 0)), support_actors])
	print("CHAPTER5_POOL_NOTE: %s live after 20 frames: garrison formations %d, initial squads %d" % [id, garrisons, initial.size()])
	_check_embedding(room, id + " garrison/support spawn")
	var waves: int = (battle.get("room_waves") as Array).size()
	if mode == "occupation":
		await _capture_all(room, battle)
		## 占领与清场同帧开始：全占门已取消未来出兵，首轮击杀在敌军能夺回任何门之前结算。
		await _kill_everything(battle, room, 40)
		if str(battle.get("completion_reason")) != "occupation":
			print("CHAPTER5_POOL_NOTE: %s occupation race: captured=%d/%d reason=%s" % [id, int(battle.call("captured_count")), int(battle.call("blue_count")), str(battle.get("completion_reason"))])
		_check(bool(battle.get("completed")) and str(battle.get("completion_reason")) == "occupation", id + " full-capture occupation victory (%s)" % str(battle.get("completion_reason")))
	else:
		## 清敌胜利路径：让我方编队退场（含此后自然援军），使门权不变、走“波次耗尽＋全场清空”；
		## 自然全占门由下面的占领路径与独立的真实AI观察负责，不在这里互相竞争（审核#5）。
		_stand_down_friendly_squads(battle)
		for wave_index: int in range(waves):
			var deployed: bool = false
			for frame: int in range(600):
				await process_frame
				_stand_down_friendly_squads(battle)
				if int(battle.get("_current_wave_index")) == wave_index and bool(battle.get("_batch_in_flight")) and str(battle.get("_batch_kind")) == "wave":
					deployed = true
					break
				if not (battle.get("response_queue") as Array).is_empty() or str(battle.get("_batch_kind")) == "response":
					_kill_source(battle, "enemy_gate_response")
					_kill_source(battle, "enemy_fortress_response")
			_check(deployed, id + " wave %d deploys" % (wave_index + 1))
			## 按派遣当帧的批次核对（_deploy_wave 一帧内整批出生）：每支编队按完整 roster 出生、与该门该槽计划一致；
			## 计划里缺席的门只能是我方曾占领过的门（占门暂停该门本波配置）。用 _roster 而非存活成员计数。
			var actors: int = 0
			var planned: Dictionary = (battle.get("room_waves") as Array)[wave_index]
			var present: Dictionary = {}
			await _frames(2)
			for spawn_entry: Dictionary in _spawn_log.filter(func(e: Dictionary) -> bool: return str(e["source"]) == "wave" and int(e["wave"]) == wave_index):
				var roster_now: Array = spawn_entry["roster"] as Array
				actors += roster_now.size()
				## 出生门＝出生瞬间最近的门出兵点；检测到本波时编队可能已离门行军，甚至已被主控角色秒杀而剪出批次。
				var born: Vector2 = spawn_entry["born"] as Vector2
				var gate_id: String = ""
				var best: float = INF
				for door_n: Node2D in room.get("door_list"):
					var spawn_at: Vector2 = door_n.global_position + (door_n.get("spawn_offset") as Vector2)
					if spawn_at.distance_to(born) < best:
						best = spawn_at.distance_to(born)
						gate_id = str(door_n.get("gate_id"))
				present[gate_id] = int(present.get(gate_id, 0)) + 1
				_check((planned["rosters"].get(gate_id, []) as Array).has(roster_now), id + " wave %d %s unit carries a planned full roster (%d)" % [wave_index + 1, gate_id, roster_now.size()])
			_spawned_actors += actors
			var suspended: Array = []
			for gate: Variant in planned["rosters"]:
				var slots: int = (planned["rosters"][gate] as Array).size()
				if slots == 0 or int(present.get(str(gate), 0)) == slots:
					continue
				suspended.append(str(gate))
				var door: Node = room.get_node_or_null(str(gate))
				var ever_captured: bool = door != null and bool(door.get("captured"))
				for entry: Dictionary in battle.get("event_log"):
					ever_captured = ever_captured or str(entry.get("key", "")) == "capture:" + str(gate)
				var keys: Array = (battle.get("event_log") as Array).filter(func(e: Dictionary) -> bool: return str(e.get("key", "")).contains(str(gate))).map(func(e: Dictionary) -> String: return str(e.get("key")) + "/" + str(e.get("action")))
				_check(ever_captured and int(present.get(str(gate), 0)) == 0, id + " wave %d %s missing slots only because our side captured it (present %d/%d; captured=%s progress=%s pending=%s log=%s)" % [wave_index + 1, str(gate), int(present.get(str(gate), 0)), slots, str(door.get("captured")) if door != null else "?", str(door.get("support_progress")) if door != null else "?", str(door.get("pending_units")) if door != null else "?", str(keys)])
			if not suspended.is_empty():
				print("CHAPTER5_POOL_NOTE: %s wave %d gates %s were captured by our side; their slots pause by rule" % [id, wave_index + 1, str(suspended)])
			_check_embedding(room, id + " wave %d spawn" % (wave_index + 1))
			_kill_source(battle, "wave")
			## Boss入场有真实无敌：等待物理帧并重试击败，不误判下一波未派遣。
			for settle: int in range(180):
				if not bool(battle.call("_batch_alive")):
					break
				await physics_frame
				_kill_source(battle, "wave")
			await _frames(30)
		await _kill_everything(battle, room, 60)
		_check(bool(battle.get("completed")) and str(battle.get("completion_reason")) == "clear", id + " clear victory after every hostile target (%s)" % str(battle.get("completion_reason")))
		_clear_spawns += 1
	await _frames(10)
	_check(bool(room.get("room_cleared")), id + " room opens its exits after victory")
	var exits: Array = room.get("exits")
	_check(not exits.is_empty() and not str(exits[0].get("option_id")).is_empty(), id + " test exit leads to the next Floor 5 map or title")

## 记录每支编队入树时的出生位置。
func _note_spawn(node: Node) -> void:
	if node.has_method(&"alive_members") and node is Node2D:
		_spawn_points[node.get_instance_id()] = (node as Node2D).global_position
		_finish_spawn_note.call_deferred(weakref(node), (node as Node2D).global_position)

## 同帧末（_tag 已写来源）补记来源、完整 roster 与所属波次；编队之后被秒杀、被批次剪除也仍计入出生。
func _finish_spawn_note(ref: WeakRef, born: Vector2) -> void:
	var node: Node = ref.get_ref() as Node
	if node == null or _note_battle == null:
		return
	_spawn_log.append({"source": str(node.get_meta(&"chapter5_source", "")), "roster": (node.get("_roster") as Array).duplicate(), "born": born,
		"wave": int(_note_battle.get("_current_wave_index"))})

## 清敌路径专用：我方支援编队（开局与自然援军）以真实伤害退场，不再进门；三名主控角色不进门计数，保留。
func _stand_down_friendly_squads(battle: Node) -> void:
	for unit: Node in battle.get("units"):
		if is_instance_valid(unit) and str(unit.get("team")) == "support":
			for member: Node in unit.call("alive_members"):
				member.call("_take_damage", 9999.0, null, &"direct")

## 所有存活演员不在墙/实体格内。
func _check_embedding(room: Node2D, label: String) -> void:
	var space: PhysicsDirectSpaceState2D = room.get_world_2d().direct_space_state
	var bad: Array = []
	for group: StringName in [&"enemy", &"chapter4_support"]:
		for node: Node in get_nodes_in_group(group):
			var actor: Node2D = node as Node2D
			if actor == null or node.is_in_group(&"chapter5_fortress") or actor.get("is_air") == true or actor.get("is_dead") == true:
				continue
			var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
			query.position = actor.global_position
			query.collision_mask = 1
			query.collide_with_bodies = true
			if not space.intersect_point(query, 1).is_empty():
				bad.append(str(actor.name) + "@" + str(actor.global_position))
	_check(bad.is_empty(), label + " no actor embedded in walls %s" % str(bad.slice(0, 4)))

## 来源批量击败（真实伤害与死亡流程）。
func _kill_source(battle: Node, source: String) -> void:
	for unit: Node in battle.get("units"):
		if is_instance_valid(unit) and str(unit.get_meta(&"chapter5_source", "")) == source:
			for member: Node in unit.call("alive_members"):
				member.call("_take_damage", 9999.0, null, &"direct")

## 反复清掉一切敌方目标（含堡垒），直到房间完成或超时。
func _kill_everything(battle: Node, room: Node2D, rounds: int) -> void:
	for round_index: int in range(rounds):
		if bool(battle.get("completed")):
			return
		for unit: Node in battle.get("units"):
			if is_instance_valid(unit) and str(unit.get("team")) == "enemy":
				for member: Node in unit.call("alive_members"):
					member.call("_take_damage", 9999.0, null, &"direct")
		for fortress: Node in get_nodes_in_group(&"chapter5_fortress"):
			if fortress.get("is_dead") != true:
				fortress.call("_take_damage", 9999.0, null, &"direct")
		await _frames(30)

## 逐门以不同士兵进门计数占领（最后一门需15人）。
func _capture_all(room: Node2D, battle: Node) -> void:
	## 同一帧内逐门真实计数占领：每门前按剩余门数重算 10/15 人要求（最后一门15人），
	## 不给敌军4秒夺回窗口——原先每门之间等帧，会与驻军夺回竞争而偶发失败（审核#5）。
	var base: int = 900000
	for door: Node in room.get("door_list"):
		if not bool(door.get("initial_blue")) or bool(door.get("captured")):
			continue
		battle.call("_refresh_capture_requirements")
		## 我方编队可能已有士兵进过这扇门：只需补足剩余人数。
		var required: int = int(ceil(float(door.get("capture_required")) - float(door.get("support_progress")) - 0.0001))
		var accepted: int = 0
		for index: int in range(required + 2):
			if bool(door.get("captured")):
				break
			door.call("accept_support", base)
			base += 1
			accepted += 1
		_check(bool(door.get("captured")) and accepted == required, str(room.get("room_id")) + " " + str(door.get("gate_id")) + " captured by exactly the %d remaining soldiers (%d)" % [required, accepted])
	_check(int(battle.call("captured_count")) == int(battle.call("blue_count")), str(room.get("room_id")) + " every blue gate captured")

## 等待处理帧。
func _frames(count: int) -> void:
	for index: int in range(count):
		await process_frame
