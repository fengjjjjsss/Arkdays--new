## ===== 资源池扩充P4：分层战斗插曲与第四层新编队回归 =====
## Run with Godot --headless --path . --script res://_tools/tests/systems/test_battle_interludes.gd
## 覆盖：配置/计划/概率/冻结、四模板编制、13图基础保持与覆盖槽、军需车队逃脱/击毁/同帧互斥、
## 交叉火力有限齐射与重排、威龙错峰、精英清剿、夺门/全占领/F1跳波取消、前三层运输/精英/急射真实房间。
extends SceneTree

var _state: Node = null ## GameState autoload。
var _checks: int = 0 ## 断言总数。
var _failures: int = 0 ## 失败数。
var _clock: float = 0.0 ## 测试驱动的物理时间。
var _shots: Array[Dictionary] = [] ## 交叉火力实际发射记录 {t, id}。
var _notes: Array[String] = [] ## 观测值（时长、距离），写入结果行便于记录。
var _bi: Script = null ## BattleInterlude（load，避免工具脚本静态引用全局类导致依赖链在autoload前编译）。
var _catalog: Script = null ## Chapter4UnitCatalog。
var _rewards: Script = null ## Chapter4Rewards。
var _unit_script: Script = null ## Chapter4Unit。
var _task_script: Script = null ## BattleInterludeTask。

## 等待 autoload 就绪。
func _initialize() -> void:
	_run.call_deferred()

## 记录失败但继续后续独立检查。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("INTERLUDE_FAIL: " + label)

## 顺序执行各段，结束时释放音频并按失败数退出。
func _run() -> void:
	_state = root.get_node("GameState")
	_bi = load("res://scene/systems/battle_interlude.gd") as Script
	_catalog = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	_rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	_unit_script = load("res://scene/chapter4/chapter4_unit.gd") as Script
	_task_script = load("res://scene/systems/battle_interlude_task.gd") as Script
	_test_config_and_plans()
	_test_templates()
	await _test_chapter4_baseline()
	await _test_convoy_escape()
	await _test_convoy_destroyed()
	await _test_convoy_same_frame()
	await _test_crossfire()
	await _test_weilong_stagger()
	await _test_rhodes_elite_and_retry()
	await _test_cancellations()
	await _test_crossfire_silence()
	await _test_unload_keeps_active()
	await _test_early_reachability()
	await _test_floor1_transport()
	await _test_floor2_elite()
	await _test_floor3_burst()
	_bi.call("set_forced", {})
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2).timeout
	print("INTERLUDE_NOTES: " + " | ".join(_notes))
	print("INTERLUDE_RESULT: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

# ------------------------------------------------------------------ 配置与计划

## 候选全部合法、ID唯一、层级主题正确；概率约30%、可复现、显式指定、冻结与新局换盐。
func _test_config_and_plans() -> void:
	var rows: Array = _bi.config().get("candidates", []) as Array
	var ids: Dictionary = {}
	var by_floor: Dictionary = {}
	for value: Variant in rows:
		var row: Dictionary = value as Dictionary
		_check(_bi.validate_candidate(row).is_empty(), "candidate valid " + str(row.get("id")) + " " + str(_bi.validate_candidate(row)))
		_check(not ids.has(str(row["id"])), "candidate id unique " + str(row["id"]))
		ids[str(row["id"])] = true
		var key: String = "%d:%s" % [int(row["floor"]), str(row["theme"])]
		by_floor[key] = int(by_floor.get(key, 0)) + 1
	_check(by_floor.has("1:transport") and not by_floor.has("1:elite_escort") and not by_floor.has("1:burst"), "floor1 transport only")
	_check(by_floor.has("2:transport") and by_floor.has("2:elite_escort") and not by_floor.has("2:burst"), "floor2 transport and elite escort")
	_check(by_floor.has("3:transport") and by_floor.has("3:elite_escort") and by_floor.has("3:burst"), "floor3 all three themes")
	for theme: String in (_bi.get_script_constant_map()["CHAPTER4_THEMES"] as Array):
		_check(by_floor.has("4:" + theme), "floor4 theme whitelisted " + theme)
	_notes.append("candidates=%d %s" % [rows.size(), str(by_floor)])
	for tier: String in ["boss", "reward", "shop", "event", "hidden", "tutorial"]:
		_check(str(_bi.generate_plan(2, "floor2_street", tier, 7)["type"]) == "none", "excluded tier " + tier)
	_check(str(_bi.generate_plan(2, "floor2_arena", "boss", 7)["reason"]) == "tier", "boss room excluded before candidates")
	_check(str(_bi.generate_plan(4, "normal_1", "normal", 7)["reason"]) == "no_candidate", "floor4 normal maps have no new formations")
	_check(str(_bi.generate_plan(1, "floor1_0", "normal", 7)["reason"]) == "no_candidate", "first trial room not whitelisted")
	_check(str(_bi.generate_plan(1, "floor1_4", "normal", 7)["reason"]) == "no_candidate", "pompeii room not whitelisted")
	for row: Dictionary in _bi.candidates_for(4, "extreme_1", "hard"):
		_check(str(row["theme"]) != "supply_convoy", "convoy never offered to hard tier")
	for case: Array in [[4, "hard_1", "hard"], [3, "chapter3_quarry", "normal"], [1, "floor1_2", "normal"], [4, "extreme_2", "extreme"]]:
		var triggered: int = 0
		var themes: Dictionary = {}
		for seed_value: int in range(10000):
			var plan: Dictionary = _bi.generate_plan(int(case[0]), str(case[1]), str(case[2]), seed_value * 7919 + 13)
			if str(plan["type"]) != "none":
				triggered += 1
				themes[str(plan["candidate"])] = int(themes.get(str(plan["candidate"]), 0)) + 1
				_check(str(plan["state"]) == "pending" and int(plan["ingots"]) == int(_bi.reward_rules(int(case[0]))["ingots"]), "triggered plan pending with floor ingots")
		var rate: float = float(triggered) / 10000.0
		_check(rate > 0.28 and rate < 0.32, "%s room chance near 30%% (%.4f)" % [case[1], rate])
		var count: int = _bi.candidates_for(int(case[0]), str(case[1]), str(case[2])).size()
		for candidate_id: String in themes:
			var share: float = float(themes[candidate_id]) / float(maxi(triggered, 1))
			_check(absf(share - 1.0 / float(count)) < 0.04, "equal candidate weight %s %.3f" % [candidate_id, share])
		_notes.append("%s rate=%.4f" % [case[1], rate])
	_check(_bi.generate_plan(3, "chapter3_camp", "hard", 99) == _bi.generate_plan(3, "chapter3_camp", "hard", 99), "same seed reproduces plan")
	_bi.call("set_forced", {"candidate": "f4_hard_1_crossfire"})
	var forced: Dictionary = _bi.generate_plan(4, "hard_1", "hard", 1)
	_check(str(forced["type"]) == "crossfire" and str(forced["candidate"]) == "f4_hard_1_crossfire", "explicit candidate bypasses chance")
	_bi.call("set_forced", {"none": true})
	_check(str(_bi.generate_plan(4, "hard_1", "hard", 1)["type"]) == "none", "explicit none")
	_bi.call("set_forced", {})
	for floor_index: int in range(1, 5):
		var reward: Dictionary = _bi.reward_rules(floor_index)
		var supply: Array = reward.get("supply", []) as Array
		_check(not supply.is_empty() and int(reward["ingots"]) == [2, 4, 6, 10][floor_index - 1], "floor reward ingots %d" % floor_index)
		for path: Variant in supply:
			_check(ResourceLoader.exists(str(path)), "supply resource exists " + str(path))
			_check(floor_index == 4 or not str(path).contains("battery") and not str(path).contains("beacon"), "early supply excludes battery/beacon")
	_state.call("reset_run")
	var first: Dictionary = _bi.plan_for(4, "hard_2", "hard", "0:hard_2")
	var again: Dictionary = _bi.plan_for(4, "hard_2", "hard", "0:hard_2")
	_check(first == again and is_same(first, again), "plan frozen per room key")
	var salt: int = _bi.run_salt()
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	var room_seed: int = int(rewards.call("room_seed", "early:1:floor1_3"))
	_check(int(rewards.call("room_seed", "early:1:floor1_3")) == room_seed and int(rewards.call("room_seed", "early:1:floor1_4")) != room_seed, "reward seed stable per room within a run")
	_state.call("reset_run")
	_check(_bi.run_salt() != salt, "new run draws a new independent salt")
	_check(int(rewards.call("room_seed", "early:1:floor1_3")) != room_seed, "new run rerolls room reward seed")
	_check(not (_state.get("chapter4_events") as Dictionary).has(str(_bi.get_script_constant_map()["STATE_PREFIX"]) + "0:hard_2"), "new run does not reuse old plan cache")

## 四个新模板：精确人数/职业、显式槽位、类别后缀兼容、前排朝向、预算拒绝A2替换。
func _test_templates() -> void:
	var expected: Dictionary = {
		"strong_group_supply_convoy": {"armored_car": 2, "police_melee": 4, "police_ranged": 4},
		"strong_phalanx_crossfire12": {"police_melee": 6, "police_ranged": 6},
		"strong_group_rhodes_elite12": {"rhodes_elite": 2, "rhodes_defender": 4, "rhodes_melee": 2, "rhodes_sniper": 2, "rhodes_caster": 2},
		"strong_squad_weilong3_yaoguai8": {"weilong": 3, "yaoguai": 8}
	}
	_check(_catalog.template_ids().size() == 26, "catalog now 26 hostile formations")
	for id: String in expected:
		var counts: Dictionary = {}
		for seed_value: int in [0, 9, 1234]:
			var roster: Array[String] = _catalog.roster(id, seed_value)
			_check(roster == _catalog.roster(id, 0), id + " roster independent of seed")
		for actor_id: String in _catalog.roster(id, 0):
			counts[actor_id] = int(counts.get(actor_id, 0)) + 1
		_check(counts == expected[id], id + " exact composition " + str(counts))
		var definition: Dictionary = _catalog.template(id)
		_check(String(definition["category"]).ends_with("group") or String(definition["category"]).ends_with("phalanx") or String(definition["category"]).ends_with("squad"), id + " known category suffix")
	_check(_catalog.roster("strong_group_supply_convoy", 0).size() == 10 and _catalog.roster("strong_phalanx_crossfire12", 0).size() == 12 and _catalog.roster("strong_group_rhodes_elite12", 0).size() == 12 and _catalog.roster("strong_squad_weilong3_yaoguai8", 0).size() == 11, "sizes 10/12/12/11")
	var unit: Node2D = _unit_script.new()
	unit.position = Vector2(100, 100)
	unit.setup("strong_phalanx_crossfire12", "enemy", 5)
	unit.checkpoint_route = PackedVector2Array([Vector2(400, 100)])
	var slots: Array[Vector2] = unit.formation_offsets()
	var roster: Array[String] = _catalog.roster("strong_phalanx_crossfire12", 0)
	var shield_x: float = 0.0
	var bow_x: float = 0.0
	for index: int in range(roster.size()):
		if roster[index] == "police_melee":
			shield_x += slots[index].x / 6.0
		else:
			bow_x += slots[index].x / 6.0
	_check(shield_x > bow_x + 10.0, "crossfire shields form the front row toward the route")
	unit.free()
	_check(not _bi.chapter4_budget_errors({"id": "synthetic", "replaces": "strong_phalanx_arts_master4_yaoguai8", "template": "strong_squad_weilong3_yaoguai8"}).is_empty(), "budget rejects replacing an A2 formation")
	_check(not _bi.chapter4_budget_errors({"id": "synthetic2", "replaces": "weak_squad_rhodes3", "template": "strong_group_supply_convoy"}).is_empty(), "budget rejects weak squad to convoy (+vehicles)")

# ------------------------------------------------------------------ 第四层

## 冻结一个第四层房间（与 test_chapter4_battle 相同夹具），返回房间。
func _new_room(id: String) -> Node2D:
	_state.call("reset_run")
	var room_scene: PackedScene = load("res://scene/chapter4/chapter4_%s.tscn" % id) as PackedScene
	var room: Node2D = room_scene.instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	for index: int in range(4):
		await physics_frame
	var battle: Node = room.get_node("WaveSpawner")
	battle.rules = battle.rules.duplicate(true) as Resource
	battle.rules.max_hostile_units = 0
	battle.rules.max_support_units = 0
	for door: Node2D in room.door_list:
		door.spawn_left = 100000.0
		door.support_left = 100000.0
	return room

## 释放夹具。
func _release(room: Node) -> void:
	if room.get("loot_ui") != null:
		room.get("loot_ui").call("close_loot")
	room.queue_free()
	current_scene = null
	await process_frame
	await process_frame

## 白名单行的实际波次：各图删波后以配置为准，测试不写死波序。
func _row_wave(candidate: String) -> int:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/battle_interludes.json")) as Dictionary
	for row: Dictionary in config["candidates"]:
		if str(row["id"]) == candidate:
			return int(row["wave"])
	return -1

## 直接装入指定波并派遣一次（与正式派遣同一入口）。
func _deploy(battle: Node, wave: int) -> void:
	battle.rules.max_hostile_units = 10
	battle.enabled = true
	battle._current_wave_index = wave
	battle._gap_left = 0.0
	battle._load_wave()
	battle.step(0.01)

## 让一支编队在冻结房间里真实运行。
func _activate(unit: Node) -> void:
	unit.process_mode = Node.PROCESS_MODE_ALWAYS

## 推进若干物理帧。
func _frames(count: int) -> void:
	for index: int in range(count):
		await physics_frame
		_clock += 1.0 / 60.0

## 13张门战图：无插曲时 room_waves 与资源一致；每个白名单槽覆盖后只改该槽，资源不变、编队随机源不动。
func _test_chapter4_baseline() -> void:
	for id: String in ["normal_1", "normal_2", "normal_3", "normal_4", "normal_5", "normal_6", "hard_1", "hard_2", "hard_3", "hard_4", "hard_5", "extreme_1", "extreme_2"]:
		_bi.call("set_forced", {"none": true})
		var room: Node2D = await _new_room(id)
		var battle: Node = room.get_node("WaveSpawner")
		var encounter: Resource = room.get("encounter") as Resource
		var original: Array = (encounter.get("waves") as Array).duplicate(true)
		_check(battle.room_waves == original, id + " no-interlude room_waves identical to encounter")
		_check((battle.get("interlude_override") as Dictionary).is_empty(), id + " no override written")
		var rng_state: int = int((battle.get("_rng") as RandomNumberGenerator).state)
		await _release(room)
		var tier: String = "extreme" if id.begins_with("extreme") else "hard" if id.begins_with("hard") else "normal"
		for row: Dictionary in _bi.candidates_for(4, id, tier):
			_bi.call("set_forced", {"candidate": str(row["id"])})
			room = await _new_room(id)
			battle = room.get_node("WaveSpawner")
			var task: Node = room.get_node_or_null("BattleInterlude")
			_check(task != null and str(task.get("theme")) == str(row["theme"]), str(row["id"]) + " task installed")
			var override: Dictionary = battle.get("interlude_override") as Dictionary
			_check(not override.is_empty() and str(override.get("template", "")) == str(row["template"]), str(row["id"]) + " override written")
			_check(int((battle.get("_rng") as RandomNumberGenerator).state) == rng_state, str(row["id"]) + " formation rng untouched")
			var differences: int = 0
			for wave_index: int in range(original.size()):
				var base: Dictionary = original[wave_index]
				var live: Dictionary = battle.room_waves[wave_index]
				_check(live["seeds"] == base["seeds"], str(row["id"]) + " seeds unchanged")
				for gate: String in (base["gates"] as Dictionary):
					var base_list: Array = base["gates"][gate]
					var live_list: Array = live["gates"][gate]
					_check(base_list.size() == live_list.size(), str(row["id"]) + " slot count unchanged")
					for slot: int in range(base_list.size()):
						var same: bool = str(base_list[slot]) == str(live_list[slot]) and base["rosters"][gate][slot] == live["rosters"][gate][slot]
						if not same:
							differences += 1
							_check(wave_index == int(row["wave"]) and gate == str(row["gate"]) and slot == int(row["slot"]), str(row["id"]) + " only the audited slot differs")
							_check(str(base_list[slot]) == str(row["replaces"]), str(row["id"]) + " replaced the audited base template")
							_check(live["rosters"][gate][slot] == _catalog.roster(str(row["template"]), 0), str(row["id"]) + " roster synced with template")
			_check(differences == 1, str(row["id"]) + " exactly one slot overridden")
			_check((encounter.get("waves") as Array) == original, str(row["id"]) + " shared encounter resource untouched")
			if str(row["theme"]) == "supply_convoy":
				var checkpoints: Dictionary = (battle.get("_tactics_plan") as Dictionary).get("checkpoints", {}) as Dictionary
				for key: Variant in row["route"]:
					_check(checkpoints.has(str(key)), str(row["id"]) + " convoy checkpoint exists " + str(key))
				var evac_found: bool = false
				for door: Node in room.door_list:
					if str(door.get("gate_id")) == str(row["evac_gate"]) and bool(door.get("initial_blue")):
						evac_found = true
				_check(evac_found, str(row["id"]) + " evac gate is an initial blue gate")
			await _release(room)
	_bi.call("set_forced", {})

## 取出插曲编队与任务。
func _interlude_unit(room: Node) -> Node2D:
	var task: Node = room.get_node("BattleInterlude")
	var reference: WeakRef = task.get("_unit") as WeakRef
	return reference.get_ref() as Node2D if reference != null else null

## 关掉一支编队的攻击与索敌，只观察行军与任务。
func _pacify(unit: Node2D) -> void:
	for actor: Node2D in unit.alive_members():
		var data: Resource = (actor.get("actor_data") as Resource).duplicate(true)
		data.set("attacks_enabled", false)
		data.set("acquisition_range", 0.0)
		actor.set("actor_data", data)

## 军需车队：运输车沿真实路线活着抵达撤离门——无奖励、无残骸、护卫保留并回到原学说。
func _test_convoy_escape() -> void:
	_bi.call("set_forced", {"candidate": "f4_extreme_1_convoy"})
	var room: Node2D = await _new_room("extreme_1")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	await _deploy(battle, 1)
	var unit: Node2D = _interlude_unit(room)
	_check(unit != null and unit.template_id == "strong_group_supply_convoy", "convoy deployed from audited slot")
	if unit == null:
		await _release(room)
		return
	_check(unit.alive_members().size() == 10, "convoy has ten bodies")
	var car: Node2D = unit.mission_actor.get_ref() as Node2D
	_check(car != null and str(car.get("actor_data").get("actor_id")) == "armored_car", "first armored car is the transport target")
	_check(car.get_node_or_null("InterludeMarker") != null, "transport has a readable marker")
	var original_route: PackedVector2Array = task.get("_escort_route") as PackedVector2Array
	_pacify(unit)
	_activate(unit)
	var start: Vector2 = car.global_position
	var frames: int = 0
	while frames < 3600 and str(task.call("state")) == "active":
		await _frames(1)
		frames += 1
	_notes.append("convoy_escape=%.1fs" % (float(frames) / 60.0))
	_check(str(task.call("state")) == "escaped" and str(task.get("outcome_reason")) == "arrived", "transport escapes alive at evac gate " + str(task.call("summary")))
	await _frames(2)
	_check(not is_instance_valid(car), "escaped vehicle left the tree")
	_check(get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty(), "escape produces no wreck")
	_check(unit.alive_members().size() == 9, "escorts and second car remain to be cleared")
	_check(unit.mission_actor == null and unit.checkpoint_index == original_route.size(), "escorts return to original post-route doctrine")
	var plan: Dictionary = task.get("plan") as Dictionary
	_check(not bool(plan["supply_issued"]) and not bool(plan["ingots_issued"]), "escape grants no interlude reward")
	_rewards.ensure_loot(str(room.get("loot_key")), "extreme", 0, 6, 1)
	_check(not _bi.append_loot(str(room.get("loot_key"))), "escaped interlude adds no loot")
	_check(int(task.get("killed_count")) == 0, "escape is not a kill")
	_check(start.distance_to(Vector2(104, 472)) > 100.0, "convoy actually travelled a route")
	await _release(room)
	_bi.call("set_forced", {})

## 军需车队：运输车途中被击毁——正常残骸、成功一次、补给一次、护卫继续；另一辆车不冒充目标。
func _test_convoy_destroyed() -> void:
	_bi.call("set_forced", {"candidate": "f4_extreme_2_convoy"})
	var room: Node2D = await _new_room("extreme_2")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	await _deploy(battle, _row_wave("f4_extreme_2_convoy"))
	var unit: Node2D = _interlude_unit(room)
	_check(unit != null, "extreme_2 convoy deployed")
	if unit == null:
		await _release(room)
		return
	_pacify(unit)
	_activate(unit)
	await _frames(90)
	var car: Node2D = unit.mission_actor.get_ref() as Node2D
	var other: Node2D = null
	for member: Node2D in unit.alive_members():
		if member != car and str(member.get("actor_data").get("actor_id")) == "armored_car":
			other = member
	other._take_damage(999.0, null, &"direct", true)
	await _frames(3)
	_check(str(task.call("state")) == "active" and int(task.get("killed_count")) == 0, "second car death never counts as the transport")
	car._take_damage(999.0, null, &"direct", true)
	await _frames(4)
	_check(str(task.call("state")) == "success" and int(task.get("killed_count")) == 1, "destroying the transport succeeds once")
	_check(not get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty(), "transport still uses its normal wreck")
	_check(is_instance_valid(task.get("supply_pickup").get_ref() if task.get("supply_pickup") != null else null), "one supply pickup at the wreck")
	var plan: Dictionary = task.get("plan") as Dictionary
	_check(bool(plan["supply_issued"]) and str(plan["supply"]).begins_with("res://resources/pickups/"), "supply issued from the floor pool")
	_check(unit.mission_actor == null and unit.alive_members().size() == 8, "escorts keep fighting after the target ends")
	var key: String = str(room.get("loot_key"))
	_rewards.ensure_loot(key, "extreme", 0, 4, 1)
	_check(_bi.append_loot(key) and not _bi.append_loot(key), "interlude ingots enter loot exactly once")
	var interlude_items: int = 0
	for item: Dictionary in _rewards.items(key):
		if str(item.get("source", "")) == "interlude":
			interlude_items += 1
			_check(int(item["amount"]) == CrisisLevel.scale_interlude_ingots(10) and str(item["kind"]) == "currency", "floor4 interlude currency amount")
	_check(interlude_items == 1, "single interlude currency entry")
	await _release(room)
	_bi.call("set_forced", {})

## 同帧撤离与致死：先撤离则不可再死；先死亡则不可再撤离；最多一个终态。
func _test_convoy_same_frame() -> void:
	for order: int in range(2):
		_bi.call("set_forced", {"candidate": "f4_extreme_1_convoy"})
		var room: Node2D = await _new_room("extreme_1")
		var battle: Node = room.get_node("WaveSpawner")
		var task: Node = room.get_node("BattleInterlude")
		await _deploy(battle, 1)
		var unit: Node2D = _interlude_unit(room)
		if unit == null:
			_check(false, "convoy deployed for same-frame test")
			await _release(room)
			continue
		var car: Node2D = unit.mission_actor.get_ref() as Node2D
		if order == 0:
			unit.release_mission_actor(car, "arrived")
			car._take_damage(999.0, null, &"direct", true)
		else:
			car._take_damage(999.0, null, &"direct", true)
			unit.release_mission_actor(car, "arrived")
		await _frames(4)
		var expected: String = "escaped" if order == 0 else "success"
		_check(str(task.call("state")) == expected, "same-frame order %d resolves to %s only" % [order, expected])
		_check(int(task.get("killed_count")) == (0 if order == 0 else 1) and bool(task.get("escaped")) == (order == 0), "same-frame exclusive outcome %d" % order)
		await _release(room)
	_bi.call("set_forced", {})

## 在编队附近放一组冻结的临时我方假人作为射击目标（生命极高，不会被打穿）。
func _dummies(battle: Node, point: Vector2) -> Node:
	var dummy: Node = battle.call("_spawn_unit", "support_placeholder", "support", point)
	for member: Node2D in dummy.call("alive_members"):
		member.current_hp = 99999.0
	return dummy

## 记录一次交叉火力发射。
func _record_shot(_origin: Vector2, _direction: Vector2, _damage: float, id: int) -> void:
	_shots.append({"t": _clock, "id": id})

## 交叉火力：每轮有限6发、两组交替、轮间≥2秒停火；缺员重排不卡死；截击只取消未释放准备；全歼成功。
func _test_crossfire() -> void:
	_bi.call("set_forced", {"candidate": "f4_hard_1_crossfire"})
	var room: Node2D = await _new_room("hard_1")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	await _deploy(battle, _row_wave("f4_hard_1_crossfire"))
	var unit: Node2D = _interlude_unit(room)
	_check(unit != null and unit.attack_schedule != null and unit.attack_schedule.mode == "crossfire", "crossfire schedule installed")
	if unit == null:
		await _release(room)
		return
	_check(unit.alive_members().size() == 12 and unit.scheduled_members().size() == 6, "six shields and six crossbows")
	var checkpoint: Vector2 = unit.checkpoint_route[0] if not unit.checkpoint_route.is_empty() else unit.center()
	_dummies(battle, checkpoint + Vector2(40, -20))
	_dummies(battle, checkpoint + Vector2(40, 20))
	_shots.clear()
	for member: Node2D in unit.scheduled_members():
		(member.get("weapon") as Node).connect(&"shot_released", _record_shot.bind(member.get_instance_id()))
	_activate(unit)
	var intercepted: bool = false
	for frame: int in range(1500):
		await _frames(1)
		if not intercepted and unit.attack_schedule.phase == "fire_b":
			for member: Node2D in unit.scheduled_members():
				var weapon: Node = member.get("weapon") as Node
				if bool(weapon.call("busy")) and not bool(weapon.get("_started")):
					var flying: int = _bolts()
					_check(member.try_interrupt_basic_attack(), "interception cancels an unreleased crossbow preparation")
					_check(_bolts() == flying, "interception leaves bolts already in flight")
					intercepted = true
					break
	_notes.append("crossfire_cycles=%d shots=%d" % [unit.attack_schedule.cycles, _shots.size()])
	_check(unit.attack_schedule.cycles >= 3 and _shots.size() >= 6, "crossfire actually fired several rounds")
	_check(unit.attack_schedule.shots_released == _shots.size(), "schedule counts real releases")
	var clusters: Array = _cluster(_shots, 1.2)
	var last_end: float = -INF
	for cluster: Array in clusters:
		var ids: Dictionary = {}
		for shot: Dictionary in cluster:
			ids[int(shot["id"])] = int(ids.get(int(shot["id"]), 0)) + 1
		_check(cluster.size() <= 6, "volley never exceeds six bolts (%d)" % cluster.size())
		_check(ids.size() == cluster.size(), "each crossbow fires at most once per volley")
		var begin: float = float((cluster[0] as Dictionary)["t"])
		if last_end > -INF:
			_check(begin - last_end >= 2.4, "ceasefire separates volleys (%.2fs)" % (begin - last_end))
		last_end = float((cluster[cluster.size() - 1] as Dictionary)["t"])
	_check(intercepted, "interception window observed")
	var bows: Array = unit.scheduled_members()
	bows[0]._take_damage(999.0, null, &"direct", true)
	bows[1]._take_damage(999.0, null, &"direct", true)
	var cycles_before: int = unit.attack_schedule.cycles
	_shots.clear()
	await _frames(600)
	_check(unit.attack_schedule.cycles >= cycles_before + 2, "regrouped volleys continue after casualties")
	for cluster: Array in _cluster(_shots, 1.2):
		_check(cluster.size() <= 4, "four remaining crossbows fire at most four per volley")
	for member: Node2D in unit.alive_members():
		member._take_damage(999.0, null, &"direct", true)
	await _frames(4)
	_check(str(task.call("state")) == "success" and int(task.get("killed_count")) == 12, "annihilating all twelve completes crossfire")
	await _release(room)
	_bi.call("set_forced", {})

## 场景中仍在飞的敌方实体弹数量。
func _bolts() -> int:
	var count: int = 0
	if current_scene != null:
		for child: Node in current_scene.get_children():
			if child.has_method(&"configure_pixel_visual") and not child.is_queued_for_deletion():
				count += 1
	return count

## 按时间间隔把发射记录切成齐射簇。
func _cluster(shots: Array[Dictionary], gap: float) -> Array:
	var result: Array = []
	var current: Array = []
	var previous: float = -INF
	for shot: Dictionary in shots:
		if not current.is_empty() and float(shot["t"]) - previous > gap:
			result.append(current)
			current = []
		current.append(shot)
		previous = float(shot["t"])
	if not current.is_empty():
		result.append(current)
	return result

## 威龙突击群：三威龙首次起手 0/0.4/0.8 秒错峰，妖怪不攻击；三威龙全灭成功、妖怪照常清场。
func _test_weilong_stagger() -> void:
	_bi.call("set_forced", {"candidate": "f4_hard_5_weilong"})
	var room: Node2D = await _new_room("hard_5")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	await _deploy(battle, 1)
	var unit: Node2D = _interlude_unit(room)
	_check(unit != null and unit.category == "strong_squad" and unit.attack_schedule != null and unit.attack_schedule.mode == "stagger", "weilong assault keeps squad doctrine with stagger")
	if unit == null:
		await _release(room)
		return
	var weilongs: Array = unit.scheduled_members()
	_check(weilongs.size() == 3 and unit.alive_members().size() == 11, "three weilong inside eight yaoguai")
	for actor: Node2D in unit.alive_members():
		if str(actor.get("actor_data").get("actor_id")) == "yaoguai":
			_check(not bool(actor.get("actor_data").get("attacks_enabled")), "yaoguai keep no attack")
	_dummies(battle, unit.center() + Vector2(0, 30))
	_activate(unit)
	await _frames(240)
	var delays: Array[float] = []
	for actor: Node2D in weilongs:
		delays.append(unit.attack_schedule.first_attack_delay(actor))
	_notes.append("weilong_first_delays=%s" % str(delays))
	_check(delays.min() >= 0.0, "all three weilong attacked")
	var ordered: Array[float] = delays.duplicate()
	ordered.sort()
	for index: int in range(3):
		_check(ordered[index] >= [0.0, 0.4, 0.8][index] - 0.02, "weilong opener %d respects stagger (%.2f)" % [index, ordered[index]])
	_check(delays.max() - delays.min() >= 0.78, "no same-frame triple opener")
	for actor: Node2D in weilongs:
		actor._take_damage(999.0, null, &"direct", true)
	await _frames(4)
	_check(str(task.call("state")) == "success" and unit.alive_members().size() == 8, "three weilong down succeeds; yaoguai remain")
	await _release(room)
	_bi.call("set_forced", {})

## 罗德岛精英清剿：12人编制、两精英标记；裂伤/援军致死同样算达成；重进同房不重抽、不重复发奖。
func _test_rhodes_elite_and_retry() -> void:
	_bi.call("set_forced", {"candidate": "f4_hard_3_rhodes"})
	var room: Node2D = await _new_room("hard_3")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	await _deploy(battle, 1)
	var unit: Node2D = _interlude_unit(room)
	_check(unit != null and unit.alive_members().size() == 12, "rhodes cleanup group twelve bodies")
	if unit == null:
		await _release(room)
		return
	var elites: Array = []
	var counts: Dictionary = {}
	for actor: Node2D in unit.alive_members():
		var key: String = "elite" if actor.is_elite else str(actor.get("actor_data").get("actor_id"))
		counts[key] = int(counts.get(key, 0)) + 1
		if actor.is_elite:
			elites.append(actor)
			_check(actor.get_node_or_null("InterludeMarker") != null, "elite target marked")
	_check(counts == {"elite": 2, "rhodes_defender": 4, "rhodes_melee": 2, "rhodes_sniper": 2, "rhodes_caster": 2}, "exact cleanup composition " + str(counts))
	elites[0].take_bleed_damage(999.0, null)
	await _frames(3)
	_check(str(task.call("state")) == "active", "one elite down is not yet success")
	elites[1]._take_damage(999.0, null, &"direct", true)
	await _frames(3)
	_check(str(task.call("state")) == "success" and unit.alive_members().size() == 10, "both elites (bleed + support damage) succeed; rest still alive")
	var key: String = str(room.get("loot_key"))
	await _release(room)
	_bi.call("set_forced", {})
	var stored: Dictionary = _bi.record(key)
	_check(str(stored.get("state", "")) == "success", "terminal state stored across room reload")
	var room_scene: PackedScene = load("res://scene/chapter4/chapter4_hard_3.tscn") as PackedScene
	room = room_scene.instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await _frames(4)
	task = room.get_node("BattleInterlude")
	battle = room.get_node("WaveSpawner")
	_check(str(task.get("theme")) == "rhodes_elite" and str(task.call("state")) == "success", "retry keeps the frozen plan without reroll")
	_check(not (battle.get("interlude_override") as Dictionary).is_empty(), "retry reproduces the same composition")
	battle.rules = battle.rules.duplicate(true) as Resource
	await _deploy(battle, 1)
	unit = _interlude_unit(room)
	if unit != null:
		for actor: Node2D in unit.alive_members():
			if actor.is_elite:
				actor._take_damage(999.0, null, &"direct", true)
		await _frames(4)
		_check(task.get("supply_pickup") == null, "retry never re-issues supply")
	await _release(room)

## 夺门压制未出生、全占领未出生、F1跳过已出生：全部取消且无回报；反扑批次不抽插曲。
func _test_cancellations() -> void:
	_bi.call("set_forced", {"candidate": "f4_hard_1_crossfire"})
	var room: Node2D = await _new_room("hard_1")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	battle.rules.max_hostile_units = 10
	battle.enabled = true
	battle._current_wave_index = _row_wave("f4_hard_1_crossfire")
	battle._load_wave()
	var target_door: Node2D = null
	for door: Node2D in battle.active_blue_doors():
		if str(door.get("gate_id")) == "Blue2":
			target_door = door
	for index: int in range(int(target_door.get("capture_required"))):
		target_door.call("accept_support", 31000 + index)
	battle._gap_left = 0.0
	for round_index: int in range(12):
		battle.step(1.01)
		_check(int(task.get("spawned_count")) == 0, "captured gate suppresses the interlude slot")
		for unit: Node in battle.units:
			if is_instance_valid(unit) and unit.team == "enemy":
				for member: Node in unit.alive_members():
					member.is_dead = true
		battle.step(0.0)
		if int(battle.get("_current_wave_index")) > _row_wave("f4_hard_1_crossfire") or bool(battle.completed):
			break
	_check(str(task.call("state")) == "cancelled" and str(task.get("outcome_reason")) == "wave_suppressed", "suppressed interlude cancelled when its wave ends " + str(task.call("summary")))
	_check(task.get("supply_pickup") == null and not bool((task.get("plan") as Dictionary)["ingots_issued"]), "cancelled interlude grants nothing")
	for value: Dictionary in battle.counterattacks:
		for template: Variant in value["templates"]:
			_check(not str(template) in ["strong_phalanx_crossfire12", "strong_group_supply_convoy", "strong_group_rhodes_elite12", "strong_squad_weilong3_yaoguai8"], "counterattacks never use interlude templates")
	await _release(room)
	room = await _new_room("hard_1")
	battle = room.get_node("WaveSpawner")
	task = room.get_node("BattleInterlude")
	battle._start_next_wave()
	for door: Node2D in battle.active_blue_doors():
		for index: int in range(int(door.get("capture_required"))):
			door.call("accept_support", 32000 + index + door.get_instance_id() % 997 * 100)
	battle.step(0.0)
	battle.step(0.0)
	_check(bool(battle.completed) and battle.completion_reason == "occupation", "all-gate occupation completes the room")
	_check(str(task.call("state")) == "cancelled" and int(task.get("spawned_count")) == 0, "occupation before spawn cancels the interlude")
	await _release(room)
	_bi.call("set_forced", {"candidate": "f4_hard_3_rhodes"})
	room = await _new_room("hard_3")
	battle = room.get_node("WaveSpawner")
	task = room.get_node("BattleInterlude")
	await _deploy(battle, 1)
	_check(int(task.get("spawned_count")) == 2, "rhodes targets spawned before skip")
	battle.force_complete_current_wave()
	await _frames(3)
	_check(str(task.call("state")) == "cancelled" and str(task.get("outcome_reason")) == "target_removed", "F1 skip cancels without kill credit")
	_check(task.get("supply_pickup") == null, "F1 skip grants no supply")
	await _release(room)
	_bi.call("set_forced", {})

## 交叉火力在真实沉默力场内：六名弩手均被抑制、零发射；力场结束后日程恢复齐射。
func _test_crossfire_silence() -> void:
	_bi.call("set_forced", {"candidate": "f4_hard_1_crossfire"})
	var room: Node2D = await _new_room("hard_1")
	var battle: Node = room.get_node("WaveSpawner")
	await _deploy(battle, _row_wave("f4_hard_1_crossfire"))
	var unit: Node2D = _interlude_unit(room)
	if unit == null:
		_check(false, "crossfire deployed for silence test")
		await _release(room)
		return
	var checkpoint: Vector2 = unit.checkpoint_route[0] if not unit.checkpoint_route.is_empty() else unit.center()
	_dummies(battle, checkpoint + Vector2(40, -20))
	_dummies(battle, checkpoint + Vector2(40, 20))
	unit.anchor_position = checkpoint
	for member: Node2D in unit.alive_members():
		member.global_position = checkpoint + member.get("formation_offset")
	_shots.clear()
	for member: Node2D in unit.scheduled_members():
		(member.get("weapon") as Node).connect(&"shot_released", _record_shot.bind(member.get_instance_id()))
	var field: Node2D = (load("res://scene/effects/silence_field.gd") as Script).new() as Node2D
	field.set("radius", 3000.0)
	field.set("duration", 7.0)
	field.process_mode = Node.PROCESS_MODE_ALWAYS
	field.position = checkpoint
	room.add_child(field)
	_activate(unit)
	await _frames(360)
	var suppressed: int = 0
	var targeted: int = 0
	for member: Node2D in unit.scheduled_members():
		if bool(member.call("is_attack_suppressed")):
			suppressed += 1
		if is_instance_valid(member.get("combat_target")):
			targeted += 1
	_check(suppressed == 6 and targeted > 0, "all six crossbows silenced while holding targets (%d/%d)" % [suppressed, targeted])
	_check(_shots.is_empty(), "silenced crossfire releases no bolts (%d)" % _shots.size())
	await _frames(600)
	_check(not _shots.is_empty(), "crossfire resumes after the silence field ends (%d)" % _shots.size())
	await _release(room)
	_bi.call("set_forced", {})

## 进行中的插曲随整个房间卸载：计划保持进行中，不误判为“目标被单独清除”；重进同房击败两精英即成功并发补给。
func _test_unload_keeps_active() -> void:
	_bi.call("set_forced", {"candidate": "f4_hard_3_rhodes"})
	var room: Node2D = await _new_room("hard_3")
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node("BattleInterlude")
	await _deploy(battle, 1)
	_check(str(task.call("state")) == "active" and int(task.get("spawned_count")) == 2, "rhodes interlude active before unload")
	var key: String = str(room.get("loot_key"))
	await _release(room)
	_bi.call("set_forced", {})
	_check(str(_bi.record(key).get("state", "")) == "active", "room unload keeps the plan active, not cancelled")
	var room_scene: PackedScene = load("res://scene/chapter4/chapter4_hard_3.tscn") as PackedScene
	room = room_scene.instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await _frames(4)
	task = room.get_node("BattleInterlude")
	battle = room.get_node("WaveSpawner")
	battle.rules = battle.rules.duplicate(true) as Resource
	await _deploy(battle, 1)
	var unit: Node2D = _interlude_unit(room)
	_check(unit != null, "reloaded room redeploys the frozen interlude")
	if unit != null:
		for actor: Node2D in unit.alive_members():
			if actor.is_elite:
				actor._take_damage(999.0, null, &"direct", true)
		await _frames(4)
		_check(str(task.call("state")) == "success" and task.get("supply_pickup") != null, "reload then both elites down succeeds with supply")
	await _release(room)

# ------------------------------------------------------------------ 前三层

## 候选所属场景路径。
func _early_path(room_id: String) -> String:
	if room_id.begins_with("floor1_"):
		return "res://scene/floor1/%s.tscn" % room_id
	if room_id.begins_with("floor2_"):
		return "res://scene/floor2/%s.tscn" % room_id
	return "res://scene/chapter3/%s.tscn" % room_id

## 进入真实前三层房间并等待标题结束；全员无敌。
func _enter_early(room_id: String) -> Node:
	_state.call("reset_run")
	_state.set("kingslayer_unlocked", true)
	_check(change_scene_to_file(_early_path(room_id)) == OK, "load " + room_id)
	for frame: int in range(12):
		await process_frame
		await physics_frame
	var ui: Node = current_scene.get_node_or_null("UI")
	var waited: int = 0
	while ui != null and bool(ui.get("level_intro_playing")) and waited < 900:
		await physics_frame
		waited += 1
	_invincible()
	return current_scene

## 全体队员无敌（开发无敌口径），避免长时间观察中整局结算换场。
func _invincible() -> void:
	for member: Node in get_nodes_in_group(&"player"):
		if member.get("dev_invincible") != null:
			member.set("dev_invincible", true)

## 用 F1 跳波入口推进到插曲所在波。
func _advance_to_wave(spawner: Node, wave: int) -> void:
	var guard: int = 0
	while int(spawner.call("get_current_wave_index")) < wave and guard < 20:
		spawner.call("force_complete_current_wave")
		guard += 1
		await physics_frame

## 每个运输/精英/急射候选：真实房间里核对配置与Marker；运输路线逐点按该兵种自身导航可达。
func _test_early_reachability() -> void:
	var rooms: Dictionary = {}
	for value: Variant in _bi.config().get("candidates", []) as Array:
		var row: Dictionary = value as Dictionary
		if int(row["floor"]) < 4 and not _bi.is_layer3_room(str(row["room"])):
			if not rooms.has(str(row["room"])):
				rooms[str(row["room"])] = []
			(rooms[str(row["room"])] as Array).append(row)
	for room_id: String in rooms:
		var room: Node = await _enter_early(room_id)
		var spawner: Node = room.get_node("WaveSpawner")
		spawner.set("enabled", false)
		for row: Dictionary in rooms[room_id]:
			var task: Node = _task_script.new()
			task.room = room as Node2D
			task.row = row
			task.theme = str(row["theme"])
			task.spawner = spawner
			var errors: Array[String] = task.validate_early_room()
			_check(errors.is_empty(), str(row["id"]) + " real room matches audit " + str(errors))
			task.free()
			if str(row["theme"]) != "transport" or not errors.is_empty():
				continue
			var group: Resource = (spawner.get("level_config") as Resource).waves[int(row["wave"])].spawn_groups[int(row["group"])]
			var origin: Marker2D = room.get_node(group.spawn_point_name) as Marker2D
			var start: Vector2 = origin.global_position
			var doors: Array = origin.get_meta(&"door_positions", []) as Array
			if not doors.is_empty():
				start = (room as Node2D).to_global(doors[0] as Vector2)
			var probe: Node2D = (group.spawn_entries[int(row["entry"])].enemy_scene.instantiate()) as Node2D
			room.add_child(probe)
			probe.global_position = start
			await physics_frame
			var points: Array[Vector2] = []
			var length: float = 0.0
			var previous: Vector2 = start
			for marker_name: Variant in (row["route"] as Array) + [row["evac"]]:
				var point: Vector2 = (room.get_node(str(marker_name)) as Marker2D).global_position
				points.append(point)
				length += previous.distance_to(point)
				previous = point
			probe.set_patrol_points(points, 0, false)
			_check(probe.patrol_points.size() == points.size(), str(row["id"]) + " every route point reachable by the carrier's own navigation")
			_check(start.distance_to(points[points.size() - 1]) > 80.0, str(row["id"]) + " evac away from spawn")
			_notes.append("%s route=%dpx eta=%.1fs" % [str(row["id"]), int(length), length / maxf(1.0, probe.config.move_speed)])
			probe.queue_free()
			await physics_frame

## 第一层运输：一名运输者活着走完路线从撤离点无掉落离场；另一图击杀运输者获得补给与额外锭。
func _test_floor1_transport() -> void:
	_bi.call("set_forced", {"candidate": "f1_1_transport"})
	var room: Node = await _enter_early("floor1_1")
	var spawner: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node_or_null("BattleInterlude")
	_check(task != null and str(task.get("theme")) == "transport" and spawner.get("interlude") == task, "floor1 transport task attached")
	if task == null:
		_bi.call("set_forced", {})
		return
	await _advance_to_wave(spawner, 1)
	var waited: int = 0
	while int(task.get("spawned_count")) == 0 and waited < 600:
		await physics_frame
		waited += 1
	_check(int(task.get("spawned_count")) == 1, "carrier spawned through the original wave entry")
	var carrier: Node2D = (task.get("_carrier") as WeakRef).get_ref() as Node2D if task.get("_carrier") != null else null
	_check(carrier != null and carrier.get_node_or_null("InterludeMarker") != null, "carrier marked")
	var pickups_before: int = _pickups_near(carrier, 99999.0)
	waited = 0
	while str(task.call("state")) == "active" and waited < 3000:
		_invincible()
		await physics_frame
		waited += 1
	_notes.append("floor1_escape=%.1fs" % (float(waited) / 60.0))
	_check(str(task.call("state")) == "escaped" and str(task.get("outcome_reason")) == "arrived", "floor1 carrier escapes alive " + str(task.call("summary")))
	await physics_frame
	await physics_frame
	_check(not is_instance_valid(carrier) or not (spawner.get("_alive_enemies") as Array).has(carrier), "escaped carrier leaves the clear count")
	_check(int(task.get("killed_count")) == 0 and task.get("supply_pickup") == null, "escape is no kill and no supply")
	var evac: Vector2 = task.get("_evac_point") as Vector2
	var near_evac: int = 0
	for node: Node in get_nodes_in_group(&"pickup"):
		if node is Node2D and (node as Node2D).global_position.distance_to(evac) < 30.0:
			near_evac += 1
	_check(near_evac == 0, "escape spawns no drop at the evac point")
	_check(pickups_before >= 0, "pickup scan")
	_bi.call("set_forced", {"candidate": "f1_2_transport"})
	room = await _enter_early("floor1_2")
	spawner = room.get_node("WaveSpawner")
	task = room.get_node("BattleInterlude")
	await _advance_to_wave(spawner, _row_wave("f1_2_transport"))
	waited = 0
	while int(task.get("spawned_count")) == 0 and waited < 600:
		await physics_frame
		waited += 1
	carrier = (task.get("_carrier") as WeakRef).get_ref() as Node2D if task.get("_carrier") != null else null
	_check(carrier != null, "floor1_2 carrier spawned")
	if carrier != null:
		carrier._take_damage(999.0, null, &"direct", true)
		for frame: int in range(6):
			await physics_frame
		_check(str(task.call("state")) == "success" and task.get("supply_pickup") != null, "killing the carrier succeeds with one supply")
		var key: String = str(room.get_node("EarlyFloorFlow").get("loot_key"))
		_rewards.ensure_loot(key, "normal", 0, 0, 1, 1)
		_check(_bi.append_loot(key) and not _bi.append_loot(key), "floor1 interlude ingots once")
		var found: bool = false
		for item: Dictionary in _rewards.items(key):
			if str(item.get("source", "")) == "interlude":
				found = int(item["amount"]) == 2
		_check(found, "floor1 interlude ingots amount 2")
	_bi.call("set_forced", {})

## 数一个点附近的道具实体。
func _pickups_near(anchor: Node2D, radius: float) -> int:
	var count: int = 0
	if anchor == null:
		return 0
	for node: Node in get_nodes_in_group(&"pickup"):
		if node is Node2D and (node as Node2D).global_position.distance_to(anchor.global_position) < radius:
			count += 1
	return count

## 第二层精英押送：原波一名暴徒换成本层精英暴徒，其余照常；精英正常死亡即达成，补给只掉一次。
func _test_floor2_elite() -> void:
	_bi.call("set_forced", {"candidate": "f2_yard_elite"})
	var room: Node = await _enter_early("floor2_yard")
	var spawner: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node_or_null("BattleInterlude")
	_check(task != null and str(task.get("theme")) == "elite_escort", "floor2 elite task attached")
	if task == null:
		_bi.call("set_forced", {})
		return
	await _advance_to_wave(spawner, _row_wave("f2_yard_elite"))
	var waited: int = 0
	while int(task.get("spawned_count")) == 0 and waited < 900:
		_invincible()
		await physics_frame
		waited += 1
	var targets: Array = task.get("targets") as Array
	_check(targets.size() == 1, "one elite escort target")
	if targets.is_empty():
		_bi.call("set_forced", {})
		return
	var elite: Node2D = targets[0] as Node2D
	_check(elite.is_elite and elite.scene_file_path.ends_with("enemy_reunion_rioter_elite.tscn"), "existing floor2 elite prototype used")
	for frame: int in range(300):
		_invincible()
		await physics_frame
	var rioters: int = 0
	var elites: int = 0
	for enemy: Node in get_nodes_in_group(&"enemy"):
		if (enemy as Node2D).scene_file_path.ends_with("enemy_reunion_rioter.tscn"):
			rioters += 1
		elif (enemy as Node2D).scene_file_path.ends_with("enemy_reunion_rioter_elite.tscn"):
			elites += 1
	_check(elites == 1 and rioters <= 5, "only one rioter replaced (%d normal + %d elite alive)" % [rioters, elites])
	if is_instance_valid(elite) and not elite.is_dead:
		elite._take_damage(999.0, null, &"direct", true)
	for frame: int in range(6):
		await physics_frame
	_check(str(task.call("state")) == "success" and int(task.get("killed_count")) == 1, "elite death completes escort")
	_check(task.get("supply_pickup") != null, "elite escort supply")
	_bi.call("set_forced", {})

## 第三层急射组：准备0.9秒→3发间隔0.18秒→长停火；截击只取消首发前准备；眩晕清掉剩余队列；全歼成功。
func _test_floor3_burst() -> void:
	_bi.call("set_forced", {"candidate": "f3_sandridge_burst"})
	var room: Node = await _enter_early("chapter3_sandridge")
	var spawner: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node_or_null("BattleInterlude")
	_check(task != null and str(task.get("theme")) == "burst", "floor3 burst task attached")
	if task == null:
		_bi.call("set_forced", {})
		return
	await _advance_to_wave(spawner, 2)
	var waited: int = 0
	while int(task.get("spawned_count")) < 5 and waited < 1200:
		_invincible()
		await physics_frame
		waited += 1
	var targets: Array = task.get("targets") as Array
	_check(targets.size() == 5, "five burst archers spawned")
	for archer: Variant in targets:
		_check(bool((archer as Node2D).call("_bursting_archer")), "burst profile installed on archer")
		(archer as Node2D).current_hp = 99999.0
	var player: Node2D = null
	for member: Node in get_nodes_in_group(&"player"):
		if member is Node2D and str(_state.call("role_of", member)) == str(_state.get("squad_controlled_role")):
			player = member as Node2D
	if player == null:
		player = get_nodes_in_group(&"player")[0] as Node2D
	var archer: Node2D = targets[0] as Node2D
	var events: Array[float] = []
	var last_count: int = 0
	var interrupted: bool = false
	var stunned: bool = false
	var after_first_ok: bool = false
	for frame: int in range(1800):
		_invincible()
		if frame % 30 == 0 and is_instance_valid(archer):
			_place_near(player, archer)
		await physics_frame
		if not is_instance_valid(archer):
			break
		var fired: int = int(archer.get("burst_shots_fired"))
		for index: int in range(fired - last_count):
			events.append(float(frame) / 60.0)
		last_count = fired
		if not interrupted and float(archer.get("_windup")) > 0.0 and events.size() >= 3:
			_check(archer.try_interrupt_basic_attack(), "interception cancels the burst preparation")
			_check(int(archer.get("_burst_left")) == 0, "no queue after cancelled preparation")
			interrupted = true
		elif interrupted and not after_first_ok and int(archer.get("_burst_left")) > 0:
			_check(not archer.try_interrupt_basic_attack(), "released burst is not interceptable")
			after_first_ok = true
		elif after_first_ok and not stunned and int(archer.get("_burst_left")) > 0:
			archer.apply_stun(0.6)
			await physics_frame
			_check(int(archer.get("_burst_left")) == 0, "stun clears the unreleased burst queue")
			stunned = true
		if stunned and events.size() >= 9:
			break
	_notes.append("burst_events=%s" % str(events))
	var bursts: Array = []
	var current: Array[float] = []
	for value: float in events:
		if not current.is_empty() and value - current[current.size() - 1] > 0.6:
			bursts.append(current)
			current = []
		current.append(value)
	if not current.is_empty():
		bursts.append(current)
	_check(bursts.size() >= 2, "several bursts observed (%d)" % bursts.size())
	if not bursts.is_empty():
		var first: Array = bursts[0]
		_check(first.size() == 3, "first burst is exactly three shots")
		_check(float(first[2]) - float(first[0]) <= 0.5, "burst shots spaced tightly")
	for index: int in range(1, bursts.size()):
		_check(float((bursts[index] as Array)[0]) - float((bursts[index - 1] as Array).back()) >= 4.0, "clear ceasefire between bursts")
	_check(interrupted and after_first_ok and stunned, "interception/stun windows observed")
	for value: Variant in targets:
		if is_instance_valid(value) and not (value as Node2D).is_dead:
			(value as Node2D)._take_damage(999999.0, null, &"direct", true)
	for frame: int in range(6):
		await physics_frame
	_check(str(task.call("state")) == "success" and int(task.get("killed_count")) == 5, "burst group annihilated succeeds")
	_bi.call("set_forced", {})

## 把主控放到弓手射程内一处无墙空地，保证急射组能真实瞄准。
func _place_near(player: Node2D, archer: Node2D) -> void:
	var space: PhysicsDirectSpaceState2D = archer.get_world_2d().direct_space_state
	for offset: Vector2 in [Vector2(90, 0), Vector2(-90, 0), Vector2(0, 90), Vector2(0, -90), Vector2(64, 64), Vector2(-64, 64), Vector2(64, -64), Vector2(-64, -64)]:
		var point: Vector2 = archer.global_position + offset
		var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
		query.position = point
		query.collision_mask = 1 | 16
		if not space.intersect_point(query).is_empty():
			continue
		var ray: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(archer.global_position, point, 1)
		if space.intersect_ray(ray).is_empty():
			player.global_position = point
			return
