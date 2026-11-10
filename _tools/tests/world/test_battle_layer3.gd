## ===== 战斗模式第三层：八房路线、Boss抽取、房间加载、据点奖励与层间接线 =====
## 依赖 autoload 的脚本一律在运行时 load，测试脚本本身不静态引用它们。
extends "res://_tools/tests/support/test_harness.gd"

const REGISTRY: String = "res://resources/config/battle_layer3_rooms.json" ## 第三层注册表。
const ROUTE_PATH: String = "res://scene/battle/layer3/layer3_route.gd" ## 第三层路线脚本。
const ROOM_PATH: String = "res://scene/battle/layer3/layer3_room.gd" ## 第三层房间脚本。
const LAYER3_START: String = "res://scene/battle/layer3/layer3_start.tscn" ## 第三层初始房。
const CHAPTER4_ENTRY: String = "res://scene/chapter4/chapter4_room.tscn" ## 第四层入口。

## 等autoload进入树后运行。
func _initialize() -> void:
	_run.call_deferred()

## 依次覆盖路线、奖励、房间与接线。
func _run() -> void:
	root.get_node("RoomFade").set("force_fade", true)
	_route_case()
	_reward_case()
	await _rooms_case()
	await _combat_case()
	await _wiring_case()
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("BATTLE_LAYER3 checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 新建一条第三层路线。
func _new_route() -> Object:
	return (load(ROUTE_PATH) as Script).new()

## 第三层房间脚本常量。
func _room_constant(name: String) -> Variant:
	return (load(ROOM_PATH) as GDScript).get_script_constant_map()[name]

## 战斗模式正式开局状态。
func _begin() -> Node:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("crisis_level", 1)
	state.set("run_mode", "battle")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	return state

## 八房：深度1只有普通，深度6固定高难，最后一房为本局干员所在的Boss房；每条路线满足保底且可快照重放。
func _route_case() -> void:
	var operators: Dictionary = {}
	var all_ok: bool = true
	for seed_value: int in range(1, 41):
		var route: Object = _new_route()
		route.call("start", seed_value * 7919)
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_value
		var tiers: Array[String] = []
		while true:
			var options: Array = route.call("choices") as Array
			if options.is_empty():
				break
			if int(route.get("depth")) == 0:
				for option: Dictionary in options:
					all_ok = all_ok and str(option["tier"]) == "normal"
			if int(route.get("depth")) == 5:
				all_ok = all_ok and options.size() == 1 and str(options[0]["tier"]) == "extreme"
			var pick: Dictionary = options[rng.randi_range(0, options.size() - 1)] as Dictionary
			tiers.append(str(pick["tier"]))
			all_ok = all_ok and bool(route.call("choose", str(pick["id"])))
		operators[str(route.call("boss_operator"))] = true
		var visited: Array = route.get("visited") as Array
		all_ok = all_ok and visited.size() == 8 and str(visited.back()) == str(route.call("boss_id"))
		all_ok = all_ok and tiers.has("shop") and tiers.has("event")
		var copy: Object = _new_route()
		all_ok = all_ok and bool(copy.call("restore", route.call("capture"))) and copy.get("visited") == visited
	check(all_ok, "layer 3 routes run eight rooms with a normal opener, a fixed extreme room, a shop, an event and the drawn Boss room")
	check(operators.size() == 4, "all four operators can be drawn as the layer 3 Boss: " + str(operators.keys()))
	var floor5: Object = (load("res://scene/chapter5/chapter5_route.gd") as Script).new()
	floor5.call("start", 99)
	check(not bool(_new_route().call("restore", floor5.call("capture"))), "a floor 5 snapshot is not accepted as a layer 3 route")

## 第三层门战：据点币每组1枚；普通／难全占领只给一类且不出效果池，高难为缩水组合，特殊币减半。
func _reward_case() -> void:
	var state: Node = _begin()
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	var crisis: Script = load("res://scene/systems/crisis_level.gd") as Script
	var normal: Dictionary = rewards.call("ensure_loot", "l3_test_normal", "normal", 3, 3, 11, 3) as Dictionary
	check(int(normal.get("point_ingots", -1)) == int(crisis.call("scale_ingots", 3)), "layer 3 stronghold coin is one per group")
	check(str(normal.get("special_type", "")) in ["currency", "collectible"], "layer 3 full capture gives one category without an effect pool")
	var extreme: Dictionary = rewards.call("ensure_loot", "l3_test_extreme", "extreme", 4, 4, 12, 3) as Dictionary
	check(str(extreme.get("special_type", "")) == "reduced", "layer 3 extreme full capture gives the reduced combination")
	var special_ingots: int = 0
	var special_effects: int = 0
	for item: Dictionary in extreme.get("items", []):
		if bool(item.get("special", false)) and str(item.get("kind", "")) == "currency":
			special_ingots = int(item.get("amount", 0))
		if bool(item.get("special", false)) and str(item.get("kind", "")) == "effect":
			special_effects += 1
	check(special_ingots == 5 and special_effects == 0, "layer 3 extreme special ingots are halved and no effect pool: %d / %d" % [special_ingots, special_effects])
	var floor4: Dictionary = rewards.call("ensure_loot", "l3_test_floor4", "normal", 3, 3, 13, 4) as Dictionary
	check(int(floor4.get("point_ingots", -1)) == int(crisis.call("scale_ingots", 6)), "floor 4 stronghold coins stay at two per group")
	state.call("reset_run")

## 换到真实房间并等标题结束。
func _enter(path: String) -> Node:
	var target: String = str((load("res://scene/systems/run_mode.gd") as Script).call("scene_for", path))
	check(change_scene_to_file(target) == OK, "load " + target)
	await scene_changed
	for frame: int in range(10):
		await physics_frame
	var deadline: int = Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		var hud: Node = current_scene.get_node_or_null("UI")
		if hud == null or not bool(hud.get("level_intro_playing")):
			break
		await create_timer(0.05, true, false, true).timeout
	return current_scene

## 每个第三层房间都能加载：首战房走正式路线，其余按直达试玩；门战图的门数与注册表一致，Boss房按干员换标题并挂上单人空降。
func _rooms_case() -> void:
	var state: Node = _begin()
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY))
	var titles: Dictionary = _room_constant("BOSS_TITLES") as Dictionary
	var templates: Dictionary = _room_constant("BOSS_TEMPLATES") as Dictionary
	var formal: Object = _new_route()
	formal.call("start", 424242)
	var opener: String = str(((formal.call("choices") as Array)[0] as Dictionary)["id"])
	check(bool(formal.call("choose", opener)), "formal opener chosen")
	for entry: Dictionary in registry["rooms"]:
		var room_id: String = str(entry["id"])
		if room_id == "l3_start":
			continue
		var route: Object = _new_route()
		route.call("start", 0)
		state.set("battle_layer3_route_state", formal.call("capture") if room_id == opener else {})
		var room: Node = await _enter(str(entry["scene_path"]))
		check(room.get_script() != null and (room.get_script() as Script).resource_path == ROOM_PATH and str(room.get("room_id")) == room_id, "room loads: " + room_id)
		if room_id == opener:
			check(not bool(room.get("standalone_preview")), "the opener loads on the formal route")
		check(room.get_node_or_null("MainlineSquad") != null, "the trio enters " + room_id)
		if str(entry["tier"]) in ["normal", "hard", "extreme", "boss"]:
			check(int(entry["red_gates"]) == 1 and int(entry["blue_gates"]) in [4, 5], "one red gate and four or five blue gates in " + room_id)
			var details: TileMapLayer = room.get_node("DynamicMapDetails") as TileMapLayer
			var gate_previews: int = 0
			for cell: Vector2i in details.get_used_cells():
				if details.get_cell_source_id(cell) == 3:
					gate_previews += 1
			check(details.tile_set.resource_path == "res://resources/layer3_tileset.tres" and details.get_used_cells().size() > 0 and gate_previews == 0, "animated details stay and gate previews give way to real doors in " + room_id)
			var unknown: Array[String] = []
			for wave: Dictionary in (room.get("encounter") as Resource).get("waves"):
				for gate_templates: Variant in (wave["gates"] as Dictionary).values():
					for template_id: Variant in gate_templates:
						if not str(template_id).begins_with("l3_"):
							unknown.append(str(template_id))
			check(unknown.is_empty(), "waves use only layer 3 rosters in " + room_id + ": " + str(unknown))
			var battle: Node = room.get_node("WaveSpawner")
			check((battle.get_script() as Script).resource_path == "res://scene/chapter5/chapter5_battle.gd" and (battle.get("doors") as Array).size() == int(entry["blue_gates"]) + int(entry["red_gates"]), "gate war configured in " + room_id)
		if str(entry["tier"]) == "boss":
			var operator: String = str(route.call("boss_operator"))
			check(str(room.get("room_title")) == str(titles[operator]), "Boss room title follows the drawn operator in " + room_id)
			var drops: Object = room.get_node("WaveSpawner").get("boss_drops") as Object
			var planned: Array[String] = []
			for plan: Dictionary in drops.get("plan"):
				planned.append(str(plan["template"]))
				check((plan["roster"] as Array).size() == 1, "the layer 3 Boss drops alone")
			check(planned == [str(templates[operator])], "Boss room airdrops the drawn operator: " + str(planned))
			room.set("room_cleared", true)
			room.call("_configure_exits")
			var gate: Node = room.get_node("LevelGate")
			check(str(gate.get("option_id")) == str(_room_constant("EXIT_TO_LAYER4")) and str(gate.get("next_level_path")) == CHAPTER4_ENTRY, "Boss room exit leads to layer 4")
	state.set("battle_layer3_route_state", {})

## Boss房真实开战：敌人从蓝门出兵，第3波开始时干员单人空降落地。
func _combat_case() -> void:
	_begin()
	var room: Node = await _enter("res://scene/battle/layer3/layer3_boss_penguin.tscn")
	var battle: Node = room.get_node("WaveSpawner")
	Engine.time_scale = 4.0
	var deadline: int = Time.get_ticks_msec() + 6000
	while Time.get_ticks_msec() < deadline and int(battle.get("_current_wave_index")) < 0:
		await process_frame
	if int(battle.get("_current_wave_index")) < 0:
		battle.call("_start_next_wave")
	deadline = Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and int(battle.call("hostile_actors")) == 0:
		await process_frame
	check(int(battle.call("hostile_actors")) > 0, "layer 3 gate war spawns enemies")
	var baoling: bool = false
	deadline = Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and not baoling:
		for unit: Node in battle.get("units") if battle.get("units") != null else []:
			for member: Variant in unit.get("members") if unit.get("members") != null else []:
				if member is Node and str((member as Node).get("actor_data").get("actor_id")) == "baoling":
					baoling = true
		await process_frame
	check(baoling, "Baoling drones join the layer 3 gate war")
	for step: int in range(2):
		battle.call("force_complete_current_wave")
		await process_frame
	var drops: Object = battle.get("boss_drops") as Object
	deadline = Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline and int(drops.get("landed")) < 1:
		await process_frame
	check(int(drops.get("landed")) == 1, "the operator Boss lands once wave 3 starts")
	Engine.time_scale = 1.0

## 第二层（第3章）Boss房出口进入第三层初始房；初始房按第三层路线开出口。
func _wiring_case() -> void:
	var state: Node = _begin()
	var heart: Node = await _enter("res://scene/chapter3/chapter3_heart.tscn")
	var heart_gate: Node = heart.get_node_or_null("LevelGate")
	check(heart_gate != null and str(heart_gate.get("next_level_path")) == LAYER3_START, "battle layer 2 Boss exit leads to layer 3")
	var start: Node = await _enter(LAYER3_START)
	var deadline: int = Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and (state.get("battle_layer3_route_state") as Dictionary).is_empty():
		await create_timer(0.05, true, false, true).timeout
	var route: Object = _new_route()
	check(bool(route.call("restore", state.get("battle_layer3_route_state"))) and int(route.get("depth")) == 0, "layer 3 start room opens a fresh route")
	var active: int = 0
	for gate_name: String in ["LevelGate", "LevelGateRight", "LevelGateMid"]:
		var gate: Node = start.get_node_or_null(gate_name)
		if gate != null and not str(gate.get("option_id")).is_empty():
			active += 1
			check(str(gate.get("next_level_path")).begins_with("res://scene/battle/layer3/layer3_normal_"), "layer 3 first exits are normal fights")
	check(active >= 2, "layer 3 start room offers two or three exits: %d" % active)
