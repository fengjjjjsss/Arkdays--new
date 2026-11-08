## ===== 第五层 P4：战斗插曲白名单——逐候选真实出生、运输终态、一次性回报与关闭还原 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_interludes.gd
## 房间以 PROCESS_MODE_DISABLED 冻结，只让被测编队真实运行；派遣走 Chapter5Battle 的正式入口。
## 强制流程说明：击败目标用真实伤害结算，撤离用真实行军；30%抽样只验证概率，不替代逐候选出生。
extends SceneTree

const REGISTRY: String = "res://resources/config/chapter5_rooms.json"
const THEMES: Array[String] = ["elite_supply_convoy", "artillery_rush", "elite_air_escort", "breach_column", "command_sweep"]
var _checks: int = 0
var _failures: int = 0
var _state: Node = null
var _bi: Script = null ## BattleInterlude。
var _rewards: Script = null ## Chapter4Rewards。
var _catalog: Script = null ## Chapter5UnitCatalog。
var _rooms: Dictionary = {} ## 房间ID -> 注册表条目。
var _notes: Array[String] = []

## 等待 autoload。
func _initialize() -> void:
	_run.call_deferred()

## 断言。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CHAPTER5_INTERLUDE_FAIL: " + label)

## 全部用例。
func _run() -> void:
	_state = root.get_node("GameState")
	_bi = load("res://scene/systems/battle_interlude.gd") as Script
	_rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	_catalog = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	for entry: Dictionary in (JSON.parse_string(FileAccess.get_file_as_string(REGISTRY)) as Dictionary)["rooms"]:
		_rooms[str(entry["id"])] = entry
	_test_config()
	_test_plans()
	await _test_candidates()
	await _test_convoy_destroyed()
	await _test_convoy_escape_around_wreck()
	await _test_convoy_owner_change()
	await _test_convoy_stall()
	await _test_artillery_rush()
	await _test_air_escort()
	await _test_breach_column()
	await _test_command_sweep()
	await _test_cancellations()
	await _test_unload_and_retry()
	_bi.call("set_forced", {})
	var audio_manager: Node = root.get_node("AudioManager")
	audio_manager.call("stop_bgm")
	## 收尾时把整棵树里的播放器（含2D音效）都停下并清空流，避免最后几帧刚响的爆炸声/BGM 在退出时仍被引用。
	for index: int in range(6):
		for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false) + root.find_children("*", "AudioStreamPlayer2D", true, false):
			audio.call("stop")
			audio.set("stream", null)
		await process_frame
	print("CHAPTER5_INTERLUDE_NOTES: " + " | ".join(_notes))
	print("CHAPTER5_INTERLUDE_RESULT: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

# ------------------------------------------------------------------ 配置

## 第五层白名单独立：主题表、模板、增量预算、回报；第四层候选与回报不变。
func _test_config() -> void:
	var rows: Array[Dictionary] = _floor5_rows()
	var themes_seen: Dictionary = {}
	var ids: Dictionary = {}
	for row: Dictionary in rows:
		_check((_bi.call("validate_candidate", row) as Array).is_empty(), "floor5 row valid %s %s" % [row["id"], str(_bi.call("validate_candidate", row))])
		_check(not ids.has(str(row["id"])), "floor5 row id unique " + str(row["id"]))
		ids[str(row["id"])] = true
		themes_seen[str(row["theme"])] = true
		_check(_rooms.has(str(row["room"])) and (str(_rooms[str(row["room"])]["tier"]) in (row["tiers"] as Array)), str(row["id"]) + " targets a registered room of its tier")
		_check(int(row["wave"]) >= 1, str(row["id"]) + " never on wave 1")
	_check(rows.size() == 25, "twenty-five floor5 candidates (two per normal/hard map, three per extreme map): %d" % rows.size())
	for theme: String in THEMES:
		_check(themes_seen.has(theme), "floor5 theme has audited candidates " + theme)
	var table: Dictionary = (_bi.call("chapter5") as Dictionary)["themes"]
	_check(table.size() == 5 and THEMES.all(func(t: String) -> bool: return table.has(t)), "five floor5 themes in the independent table")
	_check(table["command_sweep"]["tiers"] == ["extreme"] and table["command_sweep"]["replaces"] == ["strong_phalanx_mixed8"], "command sweep only replaces extreme M slots")
	var increase: Dictionary = {"c5_strong_group_elite_car6": 2, "strong_group_heli1_weilong2_arts_master2": 3, "c5_strong_group_elite_air8": 0,
		"c5_strong_group_elite_air11": -3, "c5_strong_squad_mortar_suppress5": 2, "c5_strong_squad_breach5": 0, "strong_phalanx_mixed8": -2}
	for theme: String in table:
		var after: Array = _catalog.call("roster", str(table[theme]["template"]), 0) as Array
		for replaces: Variant in table[theme]["replaces"]:
			var before: Array = _catalog.call("roster", str(replaces), 0) as Array
			_check(after.size() - before.size() == int(increase[str(replaces)]), "%s over %s actor delta %d" % [theme, replaces, after.size() - before.size()])
			_check(_vehicles(after) == _vehicles(before), "%s over %s keeps vehicle count" % [theme, replaces])
			_check(after.count("arts_master") <= before.count("arts_master"), "%s over %s never adds arts masters" % [theme, replaces])
	_check(_catalog.call("roster", "c5_interlude_supply_convoy8", 0) == ["police_melee", "police_melee", "police_melee", "c5_armored_car_elite", "police_ranged", "police_ranged", "police_ranged", "c5_police_mortar"], "convoy exact roster (elite car + 3 shield + 3 crossbow + mortar)")
	_check(_catalog.call("roster", "c5_interlude_air_escort8", 0) == _catalog.call("roster", "c5_strong_group_elite_air8", 0), "air escort equals the J roster")
	_check(_catalog.call("roster", "c5_interlude_command_sweep6", 0) == _catalog.call("roster", "c5_strong_group_commander6", 0), "command sweep reuses the K roster")
	var ids4: int = 0
	for value: Variant in (_bi.call("config") as Dictionary)["candidates"]:
		if int((value as Dictionary)["floor"]) == 4:
			ids4 += 1
	_check(ids4 == 14, "floor4 whitelist count unchanged (%d)" % ids4)
	var reward4: Dictionary = _bi.call("reward_rules", 4) as Dictionary
	var reward5: Dictionary = _bi.call("reward_rules", 5) as Dictionary
	_check(int(reward4["ingots"]) == 10 and int(reward5["ingots"]) == 12, "floor4 10 ingots kept, floor5 12 ingots")
	_check(reward5["supply"] == reward4["supply"] and (reward5["supply"] as Array).size() == 4, "floor5 supply = regen/field/speed/battery equal pool")
	var bad: Array[Dictionary] = [
		{"id": "bad_wave", "floor": 5, "theme": "artillery_rush", "tiers": ["hard"], "wave": 0, "replaces": "c5_strong_squad_mortar_suppress5", "template": "c5_interlude_artillery_rush8"},
		{"id": "bad_tier", "floor": 5, "theme": "command_sweep", "tiers": ["hard"], "wave": 3, "replaces": "strong_phalanx_mixed8", "template": "c5_interlude_command_sweep6"},
		{"id": "bad_route", "floor": 5, "theme": "elite_supply_convoy", "tiers": ["hard"], "wave": 3, "replaces": "c5_strong_group_elite_car6", "template": "c5_interlude_supply_convoy8"},
		{"id": "bad_slot", "floor": 5, "theme": "elite_air_escort", "tiers": ["hard"], "wave": 3, "replaces": "strong_squad_arts_master1_yaoguai4", "template": "c5_interlude_air_escort8"},
		{"id": "bad_template", "floor": 5, "theme": "breach_column", "tiers": ["hard"], "wave": 3, "replaces": "c5_strong_squad_breach5", "template": "c5_strong_squad_breach5"},
		{"id": "bad_theme", "floor": 5, "theme": "supply_convoy", "tiers": ["hard"], "wave": 3, "replaces": "c5_strong_group_elite_car6", "template": "strong_group_supply_convoy"}]
	for row: Dictionary in bad:
		_check(not (_bi.call("validate_candidate", row) as Array).is_empty(), "static validation rejects " + str(row["id"]))

## 载具数（普通/精英车机）。
func _vehicles(roster: Array) -> int:
	var count: int = 0
	for role: Variant in roster:
		if str(role) in ["armored_car", "helicopter", "c5_armored_car_elite", "c5_helicopter_elite"]:
			count += 1
	return count

## 白名单第五层行。
func _floor5_rows() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for value: Variant in (_bi.call("config") as Dictionary)["candidates"]:
		if int((value as Dictionary)["floor"]) == 5:
			result.append((value as Dictionary).duplicate(true))
	return result

## 30%抽样、等权、可复现、错难度无候选、第四层同名图只抽第四层行。
func _test_plans() -> void:
	_bi.call("set_forced", {})
	for room_id: String in ["c5_normal_1", "c5_hard_3"]:
		var tier: String = str(_rooms[room_id]["tier"])
		var triggered: int = 0
		var picks: Dictionary = {}
		for seed_value: int in range(10000):
			var plan: Dictionary = _bi.call("generate_plan", 5, room_id, tier, seed_value * 7919 + 13) as Dictionary
			if str(plan["type"]) != "none":
				triggered += 1
				picks[str(plan["candidate"])] = int(picks.get(str(plan["candidate"]), 0)) + 1
				_check(int(plan["ingots"]) == 12 and str(plan["supply"]).begins_with("res://resources/pickups/"), "floor5 plan carries 12 ingots and one supply")
		var rate: float = float(triggered) / 10000.0
		_check(rate > 0.28 and rate < 0.32, "%s room chance near 30%% (%.4f)" % [room_id, rate])
		_check(picks.size() == 2, room_id + " both candidates drawn")
		for key: String in picks:
			_check(absf(float(picks[key]) / float(triggered) - 0.5) < 0.04, "%s equal weight %s" % [room_id, key])
		_notes.append("%s rate=%.4f" % [room_id, rate])
	_check(_bi.call("generate_plan", 5, "c5_hard_1", "hard", 77) == _bi.call("generate_plan", 5, "c5_hard_1", "hard", 77), "same seed reproduces the floor5 plan")
	_check(str((_bi.call("generate_plan", 5, "c5_hard_1", "normal", 7) as Dictionary)["reason"]) == "no_candidate", "wrong tier has no floor5 candidate")
	_check(str((_bi.call("generate_plan", 5, "c5_hard_1", "boss", 7) as Dictionary)["reason"]) == "tier", "boss tier excluded")
	for seed_value: int in range(400):
		var plan4: Dictionary = _bi.call("generate_plan", 4, "hard_1", "hard", seed_value) as Dictionary
		if str(plan4["type"]) != "none":
			_check(str(plan4["candidate"]).begins_with("f4_") and int(plan4["ingots"]) == 10, "floor4 hard_1 still draws only floor4 rows with 10 ingots")
			break

# ------------------------------------------------------------------ 夹具

## 实例化真实第五层房间（冻结处理）；reset=false 用于同局重进同房。
func _new_room(room_id: String, reset: bool = true) -> Node2D:
	if reset:
		_state.call("reset_run")
	_state.set("chapter4_route_state", {})
	var room: Node2D = (load(str(_rooms[room_id]["scene_path"])) as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	for index: int in range(4):
		await physics_frame
	for member: Node in get_nodes_in_group(&"player"):
		member.set("dev_invincible", true)
	return room

## 释放房间。
func _release(room: Node) -> void:
	if room.get("loot_ui") != null:
		room.get("loot_ui").call("close_loot")
	room.queue_free()
	current_scene = null
	await process_frame
	await process_frame
	await process_frame

## 白名单行的实际波次：各图删波后以配置为准，测试不写死波序。
func _row_wave(candidate: String) -> int:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/battle_interludes.json")) as Dictionary
	for row: Dictionary in config["candidates"]:
		if str(row["id"]) == candidate:
			return int(row["wave"])
	return -1

## 走第五层正式派遣入口装入并派出指定波（预算/门权/覆盖回报全部照常）。
func _deploy(battle: Node, wave: int) -> void:
	battle.set("enabled", true)
	battle.set("_current_wave_index", wave)
	battle.call("_load_wave")
	battle.call("_deploy_wave")

## 插曲编队。
func _unit(room: Node) -> Node2D:
	var task: Node = room.get_node_or_null("BattleInterlude")
	if task == null:
		return null
	var reference: WeakRef = task.get("_unit") as WeakRef
	return reference.get_ref() as Node2D if reference != null else null

## 让编队真实运行。
func _activate(unit: Node) -> void:
	unit.process_mode = Node.PROCESS_MODE_ALWAYS

## 关掉一支编队的攻击与索敌，只观察行军与任务。
func _pacify(unit: Node2D) -> void:
	for actor: Node2D in unit.call("alive_members"):
		var data: Resource = (actor.get("actor_data") as Resource).duplicate(true)
		data.set("attacks_enabled", false)
		data.set("acquisition_range", 0.0)
		actor.set("actor_data", data)

## 推进物理帧。
func _frames(count: int) -> void:
	for index: int in range(count):
		await physics_frame

## 职业键。
## 精英派生的真实生命：配置生命乘一次精英倍率取整，再加房间固定环境生命（第五层+4）。
func _elite_hp(room: Node, actor_id: String) -> float:
	var config: Chapter4ActorConfig = _catalog.call("actor_config", actor_id) as Chapter4ActorConfig
	return float(maxi(1, roundi(float(config.max_hp) * config.elite_hp_multiplier)) + int(room.get_meta(&"enemy_hp_bonus", 0)))

func _role(actor: Node) -> String:
	return str((actor.get("actor_data") as Resource).get("actor_id"))

## 真实伤害击杀。
func _kill(actor: Node) -> void:
	if is_instance_valid(actor) and actor.get("is_dead") != true:
		actor.call("_take_damage", 99999.0, null, &"direct", true)

## 逐个士兵进门计数占领一门。
func _capture(door: Node, base: int) -> void:
	for index: int in range(int(door.get("capture_required")) + 2):
		if bool(door.get("captured")):
			break
		door.call("accept_support", base + index)

## 本房某蓝门。
func _door(room: Node, gate_id: String) -> Node2D:
	for door: Node2D in room.get("door_list"):
		if str(door.get("gate_id")) == gate_id:
			return door
	return null

## 冻结房间内一组高血量我方假人当射击目标。
func _dummies(battle: Node, point: Vector2) -> Node:
	var dummy: Node = battle.call("_spawn_unit", "support_placeholder", "support", point)
	for member: Node2D in dummy.call("alive_members"):
		member.set("current_hp", 99999.0)
	return dummy

# ------------------------------------------------------------------ 逐候选

## 每个候选：关闭插曲时基础配兵与资源一致；强制该候选时只改审核槽、种子与编队随机源不动；
## 真实派出该波后编队模板/roster/目标/日程正确、无嵌墙、不新增堡垒、不进敌援队列。
func _test_candidates() -> void:
	var by_room: Dictionary = {}
	for row: Dictionary in _floor5_rows():
		if not by_room.has(str(row["room"])):
			by_room[str(row["room"])] = []
		(by_room[str(row["room"])] as Array).append(row)
	for room_id: String in by_room:
		_bi.call("set_forced", {"none": true})
		var room: Node2D = await _new_room(room_id)
		var battle: Node = room.get_node("WaveSpawner")
		var encounter: Resource = room.get("encounter") as Resource
		var original: Array = (encounter.get("waves") as Array).duplicate(true)
		_check(battle.get("room_waves") == original, room_id + " interlude off: room_waves identical to the encounter")
		_check((battle.get("interlude_override") as Dictionary).is_empty(), room_id + " interlude off: no override")
		var task_off: Node = room.get_node_or_null("BattleInterlude")
		_check(task_off == null or not bool(task_off.call("active")), room_id + " interlude off: task inert")
		var rng_state: int = int((battle.get("_rng") as RandomNumberGenerator).state)
		var forts: int = get_nodes_in_group(&"chapter5_fortress").size()
		for row: Dictionary in by_room[room_id]:
			var wave: int = int(row["wave"])
			_deploy(battle, wave)
			var base_templates: Array = []
			for unit: Node in battle.get("_active_batch"):
				base_templates.append([str(unit.get_meta(&"chapter5_gate_debug", "")), str(unit.get("template_id"))])
				if str(unit.get("template_id")) == str(row["replaces"]):
					_check(unit.get("_roster") == (original[wave] as Dictionary)["rosters"][str(row["gate"])][int(row["slot"])], str(row["id"]) + " interlude off: base roster deployed")
			var found: bool = false
			for pair: Variant in base_templates:
				if str((pair as Array)[1]) == str(row["replaces"]):
					found = true
				_check(not str((pair as Array)[1]).begins_with("c5_interlude_"), str(row["id"]) + " interlude off: no interlude template deployed")
			_check(found, str(row["id"]) + " interlude off: base slot %s deployed" % str(row["replaces"]))
			for unit: Node in (battle.get("_active_batch") as Array).duplicate():
				for member: Node in unit.call("alive_members"):
					_kill(member)
			await _frames(3)
		await _release(room)
		for row: Dictionary in by_room[room_id]:
			_bi.call("set_forced", {"candidate": str(row["id"])})
			room = await _new_room(room_id)
			battle = room.get_node("WaveSpawner")
			var task: Node = room.get_node_or_null("BattleInterlude")
			var id: String = str(row["id"])
			_check(task != null and str(task.get("theme")) == str(row["theme"]) and int(task.get("floor_index")) == 5, id + " task installed on floor 5")
			var override: Dictionary = battle.get("interlude_override") as Dictionary
			_check(str(override.get("template", "")) == str(row["template"]), id + " override written")
			_check(int((battle.get("_rng") as RandomNumberGenerator).state) == rng_state, id + " formation rng untouched")
			var differences: int = 0
			var live_waves: Array = battle.get("room_waves") as Array
			for wave_index: int in range(original.size()):
				var base: Dictionary = original[wave_index]
				var live: Dictionary = live_waves[wave_index]
				_check(live["seeds"] == base["seeds"], id + " seeds unchanged")
				for gate: String in (base["gates"] as Dictionary):
					for slot: int in range((base["gates"][gate] as Array).size()):
						if str(base["gates"][gate][slot]) != str(live["gates"][gate][slot]) or base["rosters"][gate][slot] != live["rosters"][gate][slot]:
							differences += 1
							_check(wave_index == int(row["wave"]) and gate == str(row["gate"]) and slot == int(row["slot"]), id + " only the audited slot differs")
							_check(live["rosters"][gate][slot] == _catalog.call("roster", str(row["template"]), 0), id + " roster synced with template")
							var delta: int = (live["rosters"][gate][slot] as Array).size() - (base["rosters"][gate][slot] as Array).size()
							_check(int(live["hostile_count"]) - int(base["hostile_count"]) == delta, id + " wave headcount follows the roster delta")
			_check(differences == 1, id + " exactly one slot overridden")
			_check((encounter.get("waves") as Array) == original, id + " shared encounter resource untouched")
			_deploy(battle, int(row["wave"]))
			var unit: Node2D = _unit(room)
			_check(unit != null and str(unit.get("template_id")) == str(row["template"]), id + " interlude formation really spawned")
			if unit != null:
				_check(unit.get("_roster") == _catalog.call("roster", str(row["template"]), 0), id + " spawned exact roster")
				_check((battle.get("_active_batch") as Array).has(unit) and str(unit.get_meta(&"chapter5_source", "")) == "wave", id + " belongs to the active natural wave batch")
				_check((battle.get("response_queue") as Array).is_empty(), id + " no enemy response queued by the interlude")
				_check(int(task.get("spawned_count")) == int(task.get("expected_targets")) and int(task.get("expected_targets")) > 0, id + " every designated target registered (%d/%d)" % [int(task.get("spawned_count")), int(task.get("expected_targets"))])
				_check(str(task.call("state")) == "active", id + " plan active after spawn")
				_check(get_nodes_in_group(&"chapter5_fortress").size() == forts, id + " no fortress added")
				var space: PhysicsDirectSpaceState2D = room.get_world_2d().direct_space_state
				var embedded: int = 0
				for member: Node2D in unit.call("alive_members"):
					if member.get("is_air") == true:
						continue
					var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
					query.position = member.global_position
					query.collision_mask = 1
					if not space.intersect_point(query, 1).is_empty():
						embedded += 1
				_check(embedded == 0, id + " no member spawned inside walls")
				var theme: String = str(row["theme"])
				var schedule: RefCounted = unit.get("attack_schedule") as RefCounted
				if theme == "elite_supply_convoy":
					var car: Node = (unit.get("mission_actor") as WeakRef).get_ref() if unit.get("mission_actor") != null else null
					_check(car != null and _role(car) == "armored_car" and bool(car.get("is_elite")), id + " elite car is the transport")
					_check(car != null and is_equal_approx(float(car.get("max_hp")), _elite_hp(room, "c5_armored_car_elite")), id + " elite car HP %.1f (multiplier applied once)" % _elite_hp(room, "c5_armored_car_elite"))
				elif theme == "artillery_rush":
					_check(schedule != null and str(schedule.get("mode")) == "stagger" and (unit.call("scheduled_members") as Array).size() == 2, id + " two mortars staggered")
				elif theme == "elite_air_escort":
					_check(schedule != null and (unit.call("scheduled_members") as Array).size() == 3, id + " elite heli + two weilong staggered")
					var heli: Node = (task.get("targets") as Array)[0] if not (task.get("targets") as Array).is_empty() else null
					_check(heli != null and _role(heli) == "helicopter" and bool(heli.get("is_elite")) and is_equal_approx(float(heli.get("max_hp")), _elite_hp(room, "c5_helicopter_elite")), id + " elite heli HP %.1f is the target" % _elite_hp(room, "c5_helicopter_elite"))
				elif theme == "breach_column":
					_check(schedule != null and (unit.call("scheduled_members") as Array).size() == 3, id + " three bombers staggered")
				elif theme == "command_sweep":
					var targets: Array = task.get("targets") as Array
					_check(targets.size() == 1 and bool(targets[0].get("is_elite")) and is_equal_approx(float(targets[0].get("max_hp")), _elite_hp(room, "c5_rhodes_defender_elite")), id + " the elite defender (HP %.1f, no extra multiplier) is the only target" % _elite_hp(room, "c5_rhodes_defender_elite"))
			_notes.append("%s spawned=%d" % [id, (unit.call("alive_members") as Array).size() if unit != null else 0])
			await _release(room)
	_bi.call("set_forced", {})

# ------------------------------------------------------------------ 运输终态

## 精英军需车队被击毁：成功一次、残骸照常、补给一次、源石锭一次（12）；护卫留场；残骸清理不再达成。
func _test_convoy_destroyed() -> void:
	_bi.call("set_forced", {"candidate": "f5_hard_1_convoy_w4"})
	var room: Node2D = await _new_room("c5_hard_1")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	_deploy(battle, _row_wave("f5_hard_1_convoy_w4"))
	var unit: Node2D = _unit(room)
	if unit == null:
		_check(false, "hard_1 convoy deployed")
		await _release(room)
		return
	_pacify(unit)
	_activate(unit)
	await _frames(60)
	var car: Node2D = (unit.get("mission_actor") as WeakRef).get_ref() as Node2D
	for member: Node2D in unit.call("alive_members"):
		if member != car:
			_kill(member)
			break
	await _frames(3)
	_check(str(task.call("state")) == "active" and int(task.get("killed_count")) == 0, "escort death never counts as the transport")
	_kill(car)
	await _frames(4)
	_check(str(task.call("state")) == "success" and int(task.get("killed_count")) == 1, "destroying the elite car succeeds once")
	var pickup: WeakRef = task.get("supply_pickup") as WeakRef
	_check(pickup != null and is_instance_valid(pickup.get_ref()), "one supply pickup dropped")
	_check((unit.call("alive_members") as Array).size() == 6, "remaining escorts stay in the fight")
	battle.set("enabled", false)
	room.process_mode = Node.PROCESS_MODE_INHERIT ## 让坠毁阶段真实走完并登记持久残骸。
	await _frames(400)
	var wrecks: Array[Node] = get_nodes_in_group(&"chapter5_wreck")
	_check(wrecks.is_empty(), "convoy destroyed at protected deployment entrance leaves no persistent wreck (%d)" % wrecks.size())
	for wreck: Node in wrecks:
		wreck.call("receive_wreck_damage", 999.0, &"direct", "support")
	await _frames(4)
	_check(str(task.call("state")) == "success" and int(task.get("killed_count")) == 1, "clearing the wreck never completes the interlude again")
	var key: String = str(room.get("loot_key"))
	_rewards.call("ensure_loot", key, "hard", 0, 8, 1)
	_check(bool(_bi.call("append_loot", key)) and not bool(_bi.call("append_loot", key)), "interlude ingots enter loot exactly once")
	var items: int = 0
	for item: Dictionary in _rewards.call("items", key):
		if str(item.get("source", "")) == "interlude":
			items += 1
			_check(int(item["amount"]) == CrisisLevel.scale_interlude_ingots(12), "floor5 interlude currency 12")
	_check(items == 1, "single interlude currency entry")
	var first_pickup: Object = pickup.get_ref() if pickup != null else null
	task.call("_succeed")
	await _frames(2)
	var again: WeakRef = task.get("supply_pickup") as WeakRef
	_check(again != null and again.get_ref() == first_pickup, "repeated success call drops no second supply")
	await _release(room)

## 精英军需车队活着抵达撤离门：途中残骸堵在第一段路线上，车辆绕行；无奖励、无残骸、护卫保留。
func _test_convoy_escape_around_wreck() -> void:
	_bi.call("set_forced", {"candidate": "f5_hard_4_convoy_w4"})
	var room: Node2D = await _new_room("c5_hard_4")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	_deploy(battle, _row_wave("f5_hard_4_convoy_w4"))
	var unit: Node2D = _unit(room)
	if unit == null:
		_check(false, "hard_4 convoy deployed")
		await _release(room)
		return
	var car: Node2D = (unit.get("mission_actor") as WeakRef).get_ref() as Node2D
	var first: Vector2 = (unit.get("mission_route") as PackedVector2Array)[0]
	var block: Vector2 = car.global_position.lerp(first, 0.5)
	var wreck: Node2D = (load("res://scene/world/destructible_wreck.gd") as Script).new() as Node2D
	wreck.call("setup", "car", 24.0, Vector2(48, 32), null)
	wreck.position = block
	room.add_child(wreck)
	_pacify(unit)
	_activate(unit)
	var frames: int = 0
	while frames < 3600 and str(task.call("state")) == "active":
		await _frames(1)
		frames += 1
	_notes.append("convoy_escape=%.1fs" % (float(frames) / 60.0))
	_check(str(task.call("state")) == "escaped" and str(task.get("outcome_reason")) == "arrived", "convoy detours the wreck and escapes alive " + str(task.call("summary")))
	_check(is_instance_valid(wreck) and not bool(wreck.get("is_dead")), "detour, not demolition, while a lane stays open")
	await _frames(3)
	_check(not is_instance_valid(car), "escaped car left the tree")
	_check(get_nodes_in_group(&"chapter5_wreck").size() == 1 and get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty(), "escape leaves no vehicle wreck")
	_check((unit.call("alive_members") as Array).size() == 7, "escorts remain to be cleared")
	var plan: Dictionary = task.get("plan") as Dictionary
	_check(not bool(plan["supply_issued"]) and not bool(plan["ingots_issued"]) and int(task.get("killed_count")) == 0, "escape grants nothing and is not a kill")
	var key: String = str(room.get("loot_key"))
	_rewards.call("ensure_loot", key, "hard", 0, 9, 1)
	_check(not bool(_bi.call("append_loot", key)), "escaped interlude adds no loot")
	await _release(room)

## 撤离门易主：改指仍属敌方且地面可达的另一蓝门，车辆抵达新门撤离；全部蓝门失守后无撤离点。
func _test_convoy_owner_change() -> void:
	_bi.call("set_forced", {"candidate": "f5_hard_1_convoy_w4"})
	var room: Node2D = await _new_room("c5_hard_1")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	_deploy(battle, _row_wave("f5_hard_1_convoy_w4"))
	var unit: Node2D = _unit(room)
	if unit == null:
		_check(false, "hard_1 convoy deployed for owner change")
		await _release(room)
		return
	var evac_door: Node2D = _door(room, "Blue6")
	var before: Vector2 = task.call("_convoy_evac") as Vector2
	_check(before.distance_to(evac_door.global_position + (evac_door.get("spawn_offset") as Vector2)) < 1.0, "configured evac gate used while enemy-held")
	## 标记与运输任务每帧都取撤离点：配置门仍属敌方时不寻路，改指后结果缓存，不再每帧逐门跑全图 A*。
	var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").call("for_room", room) as RefCounted
	var queries: int = int(routes.get("grid_queries"))
	for index: int in range(60):
		task.call("_convoy_evac")
	_check(int(routes.get("grid_queries")) == queries, "enemy-held evac gate costs no path search")
	_capture(evac_door, 700000)
	await _frames(2)
	var after: Vector2 = task.call("_convoy_evac") as Vector2
	queries = int(routes.get("grid_queries"))
	for index: int in range(60):
		task.call("_convoy_evac")
	_check(int(routes.get("grid_queries")) == queries and (task.call("_convoy_evac") as Vector2) == after, "re-pointed evac gate is cached, not re-searched on every call")
	var target_door: Node2D = null
	for door: Node2D in room.get("door_list"):
		if bool(door.get("initial_blue")) and not bool(door.get("captured")) and after.distance_to(door.global_position + (door.get("spawn_offset") as Vector2)) < 1.0:
			target_door = door
	_check(after.is_finite() and target_door != null and target_door != evac_door, "lost evac gate re-points to another enemy-held gate " + str(target_door.get("gate_id") if target_door != null else "none"))
	_pacify(unit)
	_activate(unit)
	var car: Node2D = (unit.get("mission_actor") as WeakRef).get_ref() as Node2D
	var frames: int = 0
	var last: Vector2 = car.global_position
	while frames < 4200 and str(task.call("state")) == "active":
		await _frames(1)
		frames += 1
		if is_instance_valid(car):
			last = car.global_position
	_check(str(task.call("state")) == "escaped" and str(task.get("outcome_reason")) == "arrived" and last.distance_to(after) < 64.0, "convoy escapes at the new gate " + str(task.call("summary")))
	await _release(room)
	_bi.call("set_forced", {"candidate": "f5_hard_1_convoy_w4"})
	room = await _new_room("c5_hard_1")
	task = room.get_node("BattleInterlude")
	battle = room.get_node("WaveSpawner")
	_deploy(battle, _row_wave("f5_hard_1_convoy_w4"))
	var base: int = 800000
	for door: Node2D in room.get("door_list"):
		if bool(door.get("initial_blue")):
			_capture(door, base)
			base += 100
	await _frames(2)
	_check(not (task.call("_convoy_evac") as Vector2).is_finite(), "no enemy blue gate left: no evac point")
	var held: Node2D = _unit(room)
	if held != null:
		_kill((held.get("mission_actor") as WeakRef).get_ref() as Node)
	await _frames(4)
	_check(str(task.call("state")) == "success", "convoy destroyed after full capture still resolves once")
	await _release(room)

## 路线异常：车辆被卡住超过既有停滞阈值 → 记录诊断并按路线异常退场（escaped/timeout），不伪造成功、无奖励无残骸。
func _test_convoy_stall() -> void:
	_bi.call("set_forced", {"candidate": "f5_normal_4_convoy_w4"})
	var room: Node2D = await _new_room("c5_normal_4")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	_deploy(battle, _row_wave("f5_normal_4_convoy_w4"))
	var unit: Node2D = _unit(room)
	if unit == null:
		_check(false, "normal_4 convoy deployed")
		await _release(room)
		return
	var car: Node2D = (unit.get("mission_actor") as WeakRef).get_ref() as Node2D
	_pacify(unit)
	var data: Resource = car.get("actor_data") as Resource
	data.set("move_speed", 0.0)
	var params: Dictionary = unit.get("mission_params") as Dictionary
	params["timeout"] = 2.0
	params["stall_window"] = 1.0
	_activate(unit)
	var frames: int = 0
	while frames < 600 and str(task.call("state")) == "active":
		await _frames(1)
		frames += 1
	_check(str(task.call("state")) == "escaped" and str(task.get("outcome_reason")) == "timeout", "stalled transport ends as a route anomaly " + str(task.call("summary")))
	_check(not (task.get("diagnostics") as Array).is_empty(), "route anomaly diagnostic recorded")
	_check(not bool((task.get("plan") as Dictionary)["supply_issued"]) and get_nodes_in_group(&"chapter5_wreck").is_empty(), "anomaly grants nothing and leaves no wreck")
	await _release(room)

# ------------------------------------------------------------------ 其余主题

## 炮兵急射组：两炮首轮错峰≥0.8秒、各只放一炮不加速；全组歼灭才成功。
func _test_artillery_rush() -> void:
	_bi.call("set_forced", {"candidate": "f5_normal_1_rush_w3"})
	var room: Node2D = await _new_room("c5_normal_1")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	_deploy(battle, _row_wave("f5_normal_1_rush_w3"))
	var unit: Node2D = _unit(room)
	if unit == null:
		_check(false, "rush deployed")
		await _release(room)
		return
	var mortars: Array = unit.call("scheduled_members") as Array
	var center: Vector2 = unit.call("center") as Vector2
	_dummies(battle, center + Vector2(-150, 0))
	_activate(unit)
	var schedule: RefCounted = unit.get("attack_schedule") as RefCounted
	var frames: int = 0
	while frames < 1200 and (schedule.get("_stagger_done") as Dictionary).size() < 2:
		await _frames(1)
		frames += 1
	var delays: Array = []
	for mortar: Variant in mortars:
		if is_instance_valid(mortar):
			delays.append(float(schedule.call("first_attack_delay", mortar)))
	delays.sort()
	_check(delays.size() == 2 and delays[0] == 0.0 and delays[1] >= 0.8 - 0.02, "mortars stagger their first shot by >=0.8s " + str(delays))
	var interval: float = float((mortars[0].get("actor_data") as Resource).get("attack_interval"))
	_check(is_equal_approx(interval, 6.5), "mortar interval unchanged 6.5s (no rate multiplier)")
	var members: Array = unit.call("alive_members") as Array
	for index: int in range(members.size() - 1):
		_kill(members[index])
	await _frames(3)
	_check(str(task.call("state")) == "active" and int(task.get("killed_count")) == 5, "five of six down: rush not yet complete")
	_kill(members[members.size() - 1])
	await _frames(3)
	_check(str(task.call("state")) == "success" and int(task.get("killed_count")) == 6, "annihilating all six completes the rush")
	await _release(room)

## 精英空中护送：精英机/威龙/威龙首轮最早0/0.5/1秒；只有精英机是目标；坠毁残骸不重复达成。
func _test_air_escort() -> void:
	_bi.call("set_forced", {"candidate": "f5_hard_3_air_w3"})
	var room: Node2D = await _new_room("c5_hard_3")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	_deploy(battle, _row_wave("f5_hard_3_air_w3"))
	var unit: Node2D = _unit(room)
	if unit == null:
		_check(false, "air escort deployed")
		await _release(room)
		return
	var center: Vector2 = unit.call("center") as Vector2
	_dummies(battle, center + Vector2(60, 0))
	_dummies(battle, center + Vector2(0, 60))
	_activate(unit)
	var schedule: RefCounted = unit.get("attack_schedule") as RefCounted
	var frames: int = 0
	while frames < 1500 and (schedule.get("_stagger_done") as Dictionary).size() < 3:
		await _frames(1)
		frames += 1
	var by_slot: Dictionary = {}
	for member: Node in unit.call("scheduled_members"):
		by_slot[int(schedule.call("slot_index", member))] = [_role(member), bool(member.get("is_elite")), float(schedule.call("first_attack_delay", member))]
	_notes.append("air_stagger=" + str(by_slot))
	_check(by_slot.size() == 3 and by_slot[0][0] == "helicopter" and bool(by_slot[0][1]) and by_slot[1][0] == "weilong" and by_slot[2][0] == "weilong", "air escort slots are elite heli / weilong 1 / weilong 2 by identity " + str(by_slot))
	for slot: int in by_slot:
		var earliest: float = [0.0, 0.5, 1.0][slot]
		_check(float(by_slot[slot][2]) >= earliest - 0.02, "air escort slot %d (%s) first attack no earlier than %.1fs after first contact %s" % [slot, by_slot[slot][0], earliest, str(by_slot[slot])])
	var heli: Node = (task.get("targets") as Array)[0]
	for member: Node in unit.call("alive_members"):
		if _role(member) == "weilong":
			_kill(member)
	await _frames(3)
	_check(str(task.call("state")) == "active", "escort deaths do not complete the interlude")
	_kill(heli)
	await _frames(4)
	_check(str(task.call("state")) == "success" and int(task.get("killed_count")) == 1, "elite heli down completes the escort once")
	battle.set("enabled", false)
	room.process_mode = Node.PROCESS_MODE_INHERIT
	await _frames(600)
	for wreck: Node in get_nodes_in_group(&"chapter5_wreck"):
		wreck.call("receive_wreck_damage", 999.0, &"direct", "support")
	await _frames(4)
	_check(int(task.get("killed_count")) == 1 and bool((task.get("plan") as Dictionary)["supply_issued"]), "heli wreck lifecycle never re-triggers success")
	await _release(room)
	await _test_stagger_identity("f5_hard_3_air_w3", "c5_hard_3", _row_wave("f5_hard_3_air_w3"))
	await _test_stagger_identity("f5_normal_4_breach_w2", "c5_normal_4", _row_wave("f5_normal_4_breach_w2"))

## 错峰按身份：第三槽（威龙2 / 第三只爆虫）先接敌也不能 0 秒起手——开钟后它要等 1.0 秒、第二槽 0.5 秒，
## 第一槽（精英机 / 第一只爆虫）立即放行；领机阵亡也不改变其余槽位时刻。冻结房间直接驱动日程。
func _test_stagger_identity(candidate: String, room_id: String, wave: int) -> void:
	_bi.call("set_forced", {"candidate": candidate})
	var room: Node2D = await _new_room(room_id)
	var battle: Node = room.get_node("WaveSpawner")
	_deploy(battle, wave)
	var unit: Node2D = _unit(room)
	if unit == null:
		_check(false, candidate + " deployed for the identity probe")
		await _release(room)
		return
	var schedule: RefCounted = unit.get("attack_schedule") as RefCounted
	var slots: Dictionary = {}
	for member: Node in unit.call("scheduled_members"):
		slots[int(schedule.call("slot_index", member))] = member
	_check(slots.size() == 3 and bool(schedule.get("bind_slots")), candidate + " three identity-bound stagger slots")
	if slots.size() == 3:
		_check(int(schedule.call("gate", slots[2])) == 0, candidate + " slot 2 engaging first is held at 0s (clock starts)")
		_check(int(schedule.call("gate", slots[0])) == -1, candidate + " slot 0 may open at 0s")
		schedule.call("advance", 0.6, unit.call("scheduled_members"))
		_check(int(schedule.call("gate", slots[1])) == -1 and int(schedule.call("gate", slots[2])) == 0, candidate + " at 0.6s slot 1 released, slot 2 still held")
		_kill(slots[0])
		schedule.call("advance", 0.45, unit.call("scheduled_members"))
		_check(int(schedule.call("gate", slots[2])) == -1, candidate + " slot 2 released at 1.0s even with slot 0 dead")
	await _release(room)

## 爆破纵队：同时出生；三虫首次引信错峰；自爆也算正常死亡；开发删除取消且不发奖。
func _test_breach_column() -> void:
	_bi.call("set_forced", {"candidate": "f5_normal_4_breach_w2"})
	var room: Node2D = await _new_room("c5_normal_4")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	_deploy(battle, _row_wave("f5_normal_4_breach_w2"))
	var unit: Node2D = _unit(room)
	if unit == null:
		_check(false, "breach deployed")
		await _release(room)
		return
	_check((unit.call("alive_members") as Array).size() == 5, "whole column spawned together")
	var bombers: Array = unit.call("scheduled_members") as Array
	var center: Vector2 = unit.call("center") as Vector2
	_dummies(battle, center + Vector2(10, 0))
	_activate(unit)
	var schedule: RefCounted = unit.get("attack_schedule") as RefCounted
	var frames: int = 0
	while frames < 900 and (schedule.get("_stagger_done") as Dictionary).size() < 3 and str(task.call("state")) == "active":
		await _frames(1)
		frames += 1
	var fuse_slots: Dictionary = {}
	for bomber: Variant in bombers:
		if is_instance_valid(bomber):
			fuse_slots[int(schedule.call("slot_index", bomber))] = float(schedule.call("first_attack_delay", bomber))
	_notes.append("breach_fuse=" + str(fuse_slots))
	_check(fuse_slots.size() >= 2, "at least two bomber fuses observed " + str(fuse_slots))
	for slot: int in fuse_slots:
		var fuse: float = float(fuse_slots[slot])
		_check(fuse < 0.0 or fuse >= [0.0, 0.5, 1.0][slot] - 0.02, "bomber slot %d first fuse no earlier than its own offset %s" % [slot, str(fuse_slots)])
	frames = 0
	while frames < 900 and str(task.call("state")) == "active":
		await _frames(1)
		frames += 1
		for bomber: Variant in bombers:
			if frames == 300 and is_instance_valid(bomber) and bomber.get("is_dead") != true:
				_kill(bomber)
	_check(str(task.call("state")) == "success" and int(task.get("killed_count")) == 3, "three bombers dying (self-destruct counts) complete the column " + str(task.call("summary")))
	await _release(room)
	_bi.call("set_forced", {"candidate": "f5_normal_4_breach_w2"})
	room = await _new_room("c5_normal_4")
	battle = room.get_node("WaveSpawner")
	task = room.get_node("BattleInterlude")
	_deploy(battle, _row_wave("f5_normal_4_breach_w2"))
	unit = _unit(room)
	var bomber_list: Array = unit.call("scheduled_members") as Array
	(bomber_list[0] as Node).call("self_destruct")
	await _frames(3)
	_check(int(task.get("killed_count")) == 1, "self-destruct counts as a normal death")
	(bomber_list[1] as Node).queue_free()
	await _frames(3)
	_check(str(task.call("state")) == "cancelled" and str(task.get("outcome_reason")) == "target_removed", "developer deletion cancels the column")
	_check(not bool((task.get("plan") as Dictionary)["supply_issued"]), "cancelled column grants nothing")
	await _release(room)

## 指挥清剿（高难M槽）：走二番战！龙门近卫局！第7波 Blue9 的真实白名单候选，只击败指定精英重装即成功，HP不另乘倍率；
## 两支原K驻军不被插曲改动。
func _test_command_sweep() -> void:
	_bi.call("set_forced", {"candidate": "f5_extreme_1_sweep_w7"})
	var room: Node2D = await _new_room("c5_extreme_1")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	var commanders: int = 0
	for garrison: Dictionary in (room.get("encounter") as Resource).get("garrisons"):
		commanders += 1 if str(garrison["template"]) == "c5_strong_group_commander6" else 0
	_check(commanders == 2, "the two K garrisons stay untouched by the sweep")
	_deploy(battle, _row_wave("f5_extreme_1_sweep_w7"))
	var unit: Node = _unit(room)
	_check(unit != null and str(unit.get("template_id")) == "c5_interlude_command_sweep6", "command sweep really replaces the wave 7 Blue9 M slot")
	if unit == null:
		await _release(room)
		return
	_activate(unit)
	var targets: Array = task.get("targets") as Array
	_check(int(task.get("expected_targets")) == 1 and targets.size() == 1, "only the elite defender is the sweep target")
	var expected_hp: float = _elite_hp(room, "c5_rhodes_defender_elite")
	_check(targets.size() == 1 and is_equal_approx(float(targets[0].get("max_hp")), expected_hp) and bool(targets[0].get("is_elite")), "sweep elite HP %.1f like K (no extra multiplier) actual %.1f" % [expected_hp, float(targets[0].get("max_hp")) if not targets.is_empty() else -1.0])
	for member: Node in unit.call("alive_members"):
		if not targets.has(member):
			_kill(member)
			break
	await _frames(2)
	_check(str(task.call("state")) == "active", "an escort death does not complete the sweep")
	_kill(targets[0])
	await _frames(2)
	_check(str(task.call("state")) == "success", "defeating the designated elite completes the sweep")
	await _release(room)

# ------------------------------------------------------------------ 取消与锁

## 未出生被占门压制、F1跳波、全占门取消：均取消，不补刷、不发奖。
func _test_cancellations() -> void:
	_bi.call("set_forced", {"candidate": "f5_hard_2_rush_w2"})
	var room: Node2D = await _new_room("c5_hard_2")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	_capture(_door(room, "Blue2"), 600000)
	await _frames(2)
	_deploy(battle, _row_wave("f5_hard_2_rush_w2"))
	_check(_unit(room) == null and int(task.get("spawned_count")) == 0, "captured gate suppresses the interlude slot")
	for unit: Node in (battle.get("_active_batch") as Array).duplicate():
		for member: Node in unit.call("alive_members"):
			_kill(member)
	battle.call("_advance_planned_wave")
	_check(str(task.call("state")) == "cancelled" and str(task.get("outcome_reason")) == "wave_suppressed", "suppressed slot cancels when its wave leaves " + str(task.call("summary")))
	await _release(room)
	_bi.call("set_forced", {"candidate": "f5_hard_2_rush_w2"})
	room = await _new_room("c5_hard_2")
	battle = room.get_node("WaveSpawner")
	task = room.get_node("BattleInterlude")
	battle.set("_current_wave_index", 1)
	battle.call("_load_wave")
	battle.call("force_complete_current_wave")
	_check(str(task.call("state")) == "cancelled" and int(battle.get("_current_wave_index")) == 2, "F1 skipping the interlude wave cancels it")
	_check((battle.get("room_waves") as Array)[2] == (room.get("encounter").get("waves") as Array)[2], "later waves receive no make-up interlude")
	await _release(room)
	_bi.call("set_forced", {"candidate": "f5_hard_2_rush_w2"})
	room = await _new_room("c5_hard_2")
	battle = room.get_node("WaveSpawner")
	task = room.get_node("BattleInterlude")
	battle.call("_start_next_wave")
	for unit: Node in (battle.get("units") as Array).duplicate():
		if str(unit.get("team")) == "enemy":
			for member: Node in unit.call("alive_members"):
				_kill(member)
	var base: int = 610000
	for door: Node2D in room.get("door_list"):
		if bool(door.get("initial_blue")):
			_capture(door, base)
			base += 100
	for fortress: Node in get_nodes_in_group(&"chapter5_fortress"):
		_kill(fortress)
	for index: int in range(240):
		battle.call("step", 1.0 / 60.0)
		await physics_frame
		for unit: Node in (battle.get("units") as Array).duplicate():
			if is_instance_valid(unit) and str(unit.get("team")) == "enemy":
				for member: Node in unit.call("alive_members"):
					_kill(member)
		if bool(battle.get("completed")):
			break
	_check(bool(battle.get("completed")) and str(battle.get("completion_reason")) == "occupation", "full capture wins by occupation (%s)" % str(battle.get("completion_reason")))
	_check(str(task.call("state")) == "cancelled" and int(task.get("spawned_count")) == 0, "full capture cancels the unspawned interlude " + str(task.call("summary")))
	_check(not bool((task.get("plan") as Dictionary)["ingots_issued"]), "cancelled interlude never enters loot")
	await _release(room)

## 卸载不伪装战斗死亡；同局重进同房读回冻结计划；成功后重试不再发补给或源石锭。
func _test_unload_and_retry() -> void:
	_bi.call("set_forced", {"candidate": "f5_hard_3_air_w5"})
	var room: Node2D = await _new_room("c5_hard_3")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	var key: String = str(room.get("loot_key"))
	_deploy(battle, _row_wave("f5_hard_3_air_w5"))
	var plan: Dictionary = task.get("plan") as Dictionary
	_check(str(plan["state"]) == "active", "air escort active before unload")
	await _release(room)
	plan = _bi.call("record", key) as Dictionary
	_check(str(plan["state"]) == "active" and not bool(plan["supply_issued"]), "room unload is not a combat death (plan stays active)")
	_bi.call("set_forced", {})
	room = await _new_room("c5_hard_3", false)
	battle = room.get_node("WaveSpawner")
	task = room.get_node("BattleInterlude")
	_check(is_same(task.get("plan"), plan) and str(task.get("theme")) == "elite_air_escort", "re-entering the room reads back the frozen plan")
	_deploy(battle, _row_wave("f5_hard_3_air_w5"))
	_kill((task.get("targets") as Array)[0])
	await _frames(4)
	_check(str(task.call("state")) == "success" and bool(plan["supply_issued"]), "retry completes and issues supply once")
	_rewards.call("ensure_loot", key, "hard", 0, 8, 1)
	_check(bool(_bi.call("append_loot", key)), "retry success issues ingots once")
	await _release(room)
	room = await _new_room("c5_hard_3", false)
	battle = room.get_node("WaveSpawner")
	task = room.get_node("BattleInterlude")
	_deploy(battle, _row_wave("f5_hard_3_air_w5"))
	var targets: Array = task.get("targets") as Array
	if not targets.is_empty():
		_kill(targets[0])
	await _frames(4)
	_check(str(task.call("state")) == "success" and task.get("supply_pickup") == null, "second retry after success drops no supply")
	_check(not bool(_bi.call("append_loot", key)), "second retry adds no ingots")
	await _release(room)
