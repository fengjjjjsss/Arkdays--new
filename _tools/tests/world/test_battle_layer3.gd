## ===== 战斗模式第三层：八房路线、Boss抽取、房间加载、据点奖励、插曲与层间接线 =====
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
	await _cart_case()
	await _interlude_case()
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
		var catalog: Script = load("res://scene/items/collectible_catalog.gd") as Script
		check(int(catalog.call("current_chapter")) == 3 and int(catalog.call("content_chapter")) == 2, "rules resolve to layer 3 in " + room_id)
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
			check(str(gate.get("_option_title")) == "安全的角落", "the fourth-layer gate shows the safe room category")
	state.set("battle_layer3_route_state", {})

## Boss房真实开战：敌人从蓝门出兵，第3波开始时干员单人空降落地。
func _combat_case() -> void:
	_begin()
	var room: Node = await _enter("res://scene/battle/layer3/layer3_boss_penguin.tscn")
	var battle: Node = room.get_node("WaveSpawner")
	check(room.get_node_or_null("OperatorBossHUD") == null, "Boss HUD is absent before landing")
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
	var auras: Script = load("res://scene/chapter5/chapter5_boss_auras.gd")
	var aura_id: String = "enemy_" + str(room.get("_boss_operator"))
	check(not bool(auras.call("active", battle, aura_id)), "the room aura is inactive before the operator lands")
	for step: int in range(2):
		battle.call("force_complete_current_wave")
		await process_frame
	var drops: Object = battle.get("boss_drops") as Object
	deadline = Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline and int(drops.get("landed")) < 1:
		await process_frame
	check(int(drops.get("landed")) == 1, "the operator Boss lands once wave 3 starts")
	Engine.time_scale = 1.0
	var line_host: Node = await _dialogue_host(room, "")
	var operator: String = str(room.get("_boss_operator"))
	var expected: Array = (_room_constant("BOSS_LINES") as Dictionary).get(operator, []) as Array
	check(bool(room.get("_boss_line_played")) and line_host != null and expected.size() == 2, "the landing operator speaks one line: " + operator)
	if line_host != null:
		line_host.call("_on_dialogue_finished")
	var boss: Node = null
	for actor: Node in get_nodes_in_group(&"chapter5_aura_source"):
		if str(actor.get_meta(&"chapter5_boss_id", "")) == "enemy_" + operator:
			boss = actor
	check(bool(auras.call("active", battle, aura_id)), "the landed operator activates the room aura")
	check(boss != null, "the real operator actor is available for the death check")
	if boss == null:
		return
	var boss_hud: CanvasLayer = room.get_node_or_null("OperatorBossHUD") as CanvasLayer
	check(boss_hud != null and boss_hud.visible, "the landed Boss shows the shared HUD")
	if boss_hud != null:
		var bar: ProgressBar = boss_hud.get_node("Panel/Bar") as ProgressBar
		var title: Label = boss_hud.get_node("Panel/Title") as Label
		var maximum: float = float(boss.get("max_hp"))
		check(is_equal_approx(bar.max_value, maximum) and title.text == str(expected[0]) and not bar.show_percentage, "Boss HUD retains only the operator name and shows HP graphically")
		boss.set("current_hp", maximum * 0.25)
		await process_frame
		await process_frame
		check(is_equal_approx(bar.value, maximum * 0.25) and boss_hud.get("_low_hp_tween") != null, "Boss HUD updates current HP and flashes at low HP")
		var meter: ProgressBar = (boss_hud.get("_ultimate_bars") as Array)[0] as ProgressBar
		var data: Resource = boss.get("data") as Resource
		boss.set("skill_phase", &"wait")
		boss.set("skill_left", float(data.get("first_skill_delay")) * 0.5)
		boss_hud.call("refresh")
		check(is_equal_approx(meter.value, 0.5), "Boss HUD fills from the first skill timer")
		boss.set("skill_phase", &"windup")
		boss_hud.call("refresh")
		check(is_equal_approx(meter.value, 1.0), "Boss ultimate is full during windup")
		boss.set("skill_phase", &"active")
		boss.set("skill_elapsed", float(data.get("skill_duration")) * 0.5)
		boss_hud.call("refresh")
		check(is_equal_approx(meter.value, 0.25), "Boss ultimate meter retracts quickly after casting")
		boss.set("skill_phase", &"cooldown")
		boss.set("skill_left", float(data.get("skill_cooldown")))
		boss_hud.call("refresh")
		check(is_zero_approx(meter.value), "Boss ultimate meter reaches zero at skill end")
	var state: Node = root.get_node("GameState")
	var boss_drops: Script = load("res://scene/items/collectible_boss_drops.gd")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 0
	while true:
		var seed_value: int = int(rng.seed)
		if rng.randf() < 0.20:
			rng.seed = seed_value
			break
		rng.seed = seed_value + 1
	boss_drops.call("begin", boss)
	boss.set("current_hp", 0.0)
	var drop: Dictionary = boss_drops.call("settle", boss, operator, rng)
	boss.call("_die")
	check(not bool(auras.call("active", battle, aura_id)), "the room aura ends immediately on operator defeat")
	check(boss_hud != null and not boss_hud.visible, "Boss HUD hides immediately on defeat")
	var id: String = str(drop.get("collectible_id", ""))
	var owned: Dictionary = state.get("collectibles") as Dictionary
	check(not id.is_empty() and bool(drop.get("pending_loot", false)) and not owned.has(id), "the operator's exclusive drop waits for loot")
	room.call("_on_room_completed", "waves")
	var outro: Node = await _dialogue_host(room, "battle_layer3_outro")
	check(outro != null, "the layer 3 Boss room plays its outro before the loot")
	if outro != null:
		outro.call("_on_dialogue_finished")
	check(bool((state.get("campaign_dialogue_seen") as Dictionary).get("battle_layer3_outro", false)), "the layer 3 outro completes")
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	var key: String = str(room.get("loot_key"))
	var pending: Array[Dictionary] = []
	for item: Dictionary in rewards.call("items", key):
		if bool(item.get("boss_drop", false)):
			pending.append(item)
	check(pending.size() == 1 and str(pending[0]["collectible_id"]) == id and not owned.has(id), "clear lists the operator drop exactly once before claiming")
	if not pending.is_empty():
		check(bool(rewards.call("claim_item", key, str(pending[0]["id"]))) and int(owned.get(id, 0)) == 1, "claiming the loot grants the operator collectible")

## 校验小车各波的门、槽位、名册和总人数，并通过门战编队的成员创建入口生成。
func _cart_case() -> void:
	_begin()
	var slots: Array[Array] = [
		["normal_1", 0, "Blue0", 0, "guard_cart3", ["l3_guard_cart", "l3_guard_cart", "l3_guard_cart"]],
		["normal_1", 2, "Blue0", 0, "mixed_cart4", ["l3_guard_cart", "l3_guard_cart", "l3_medic_cart", "l3_medic_cart"]],
		["normal_2", 1, "Blue3", 0, "medic_cart3", ["l3_medic_cart", "l3_medic_cart", "l3_medic_cart"]],
		["normal_2", 3, "Blue2", 1, "bomb_cart2", ["l3_bomb_cart", "l3_bomb_cart"]],
		["hard_1", 1, "Blue0", 0, "medic_cart3", ["l3_medic_cart", "l3_medic_cart", "l3_medic_cart"]],
		["hard_1", 2, "Blue4", 0, "mixed_cart4", ["l3_guard_cart", "l3_guard_cart", "l3_medic_cart", "l3_medic_cart"]],
		["hard_2", 1, "Blue3", 0, "guard_cart3", ["l3_guard_cart", "l3_guard_cart", "l3_guard_cart"]],
		["extreme_1", 1, "Blue0", 0, "bomb_cart2", ["l3_bomb_cart", "l3_bomb_cart"]],
		["extreme_1", 2, "Blue1", 1, "medic_cart3", ["l3_medic_cart", "l3_medic_cart", "l3_medic_cart"]],
	]
	var unit_script: Script = load("res://scene/chapter4/chapter4_unit.gd") as Script
	var room: Node2D = Node2D.new()
	var previous: Node = current_scene
	current_scene = null
	if previous != null:
		previous.queue_free()
		await process_frame
	root.add_child(room)
	current_scene = room
	for slot: Array in slots:
		var encounter: Resource = load("res://resources/config/battle_layer3_%s.tres" % slot[0])
		var wave: Dictionary = (encounter.get("waves") as Array)[slot[1]]
		var gates: Dictionary = wave["gates"]
		var rosters: Dictionary = wave["rosters"]
		var index: int = int(slot[3])
		var template: String = "l3_squad_" + str(slot[4])
		var gate_templates: Array = gates[slot[2]] as Array
		var gate_rosters: Array = rosters[slot[2]] as Array
		var gate_seeds: Array = (wave["seeds"] as Dictionary)[slot[2]] as Array
		var valid: bool = gate_templates.size() == gate_rosters.size() and gate_templates.size() == gate_seeds.size() and index < gate_templates.size()
		check(valid, "cart slot has a template, roster and seed: " + template)
		if not valid:
			continue
		if index > 0:
			check(gate_templates[0] == "l3_squad_rhodes3" and gate_seeds[0] != gate_seeds[index], "same-gate reinforcement preserves the original squad and uses a distinct seed")
		var count: int = 0
		for wave_gate_rosters: Array in rosters.values():
			for roster: Array in wave_gate_rosters:
				count += roster.size()
		check(gate_templates[index] == template and gate_rosters[index] == slot[5] and count == int(wave["hostile_count"]), "authored cart slot and wave count: " + template)
		var unit: Node2D = unit_script.new() as Node2D
		unit.call("setup", template, "enemy", 31)
		unit.call("set_authored_roster", gate_rosters[index])
		room.add_child(unit)
		var actual: Array[String] = []
		for member: Node in unit.get("members"):
			actual.append(str((member.get("actor_data") as Resource).get("actor_id")))
		check(actual == slot[5], "cart roster instantiates: " + template)
		unit.free()
	await _cart_combat(room)
	await _machine_deaths(room, unit_script)


## 真实物理帧验证碰撞、治疗弹被拦截以及引信未走完时被击杀。
func _cart_combat(room: Node2D) -> void:
	var player: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	player.position = Vector2(150, 100)
	room.add_child(player)
	player.set_physics_process(false)
	var guard: Node2D = _spawn_cart_actor(room, "l3_guard_cart", Vector2(100, 100))
	check(float(guard.get("current_hp")) == 6.0, "guard cart starts with 6 HP")
	for frame: int in range(60):
		await physics_frame
	check(is_equal_approx(float(player.get("current_hp")), 2.0), "guard cart drives into the player for one contact damage")
	guard.queue_free()
	player.position = Vector2(250, 180)
	await physics_frame
	var medic: Node2D = _spawn_cart_actor(room, "l3_medic_cart", Vector2(100, 100))
	var patient: Node2D = _spawn_cart_actor(room, "rhodes_melee", Vector2(180, 100))
	check(float(medic.get("current_hp")) == 10.0, "medic cart starts with 10 HP")
	patient.set_physics_process(false)
	var injured: float = float(patient.get("max_hp")) - 3.0
	patient.set("current_hp", injured)
	for frame: int in range(100):
		await physics_frame
	check(is_equal_approx(float(patient.get("current_hp")), injured + 2.0), "first treatment round restores two HP to the enemy")
	player.position = Vector2(140, 94)
	player.set("current_hp", 1.0)
	patient.set("current_hp", injured)
	for frame: int in range(150):
		await physics_frame
	check(is_equal_approx(float(player.get("current_hp")), 1.5) and is_equal_approx(float(patient.get("current_hp")), injured), "the player intercepts the treatment round for half a heart")
	medic.queue_free()
	player.position = Vector2(200, 100)
	player.set("current_hp", 3.0)
	player.call("_update_invincibility", 10.0)
	var bomb: Node2D = _spawn_cart_actor(room, "l3_bomb_cart", Vector2(182, 100))
	check(float(bomb.get("current_hp")) == 8.0, "bomb cart starts with 8 HP")
	for frame: int in range(75):
		await physics_frame
	var weapon: Node = bomb.get("weapon") as Node
	check(float(weapon.call("fuse_progress")) >= 0.0 and float(player.get("current_hp")) == 3.0, "bomb cart arms without early damage")
	bomb.call("_take_damage", 8.0, player)
	for frame: int in range(125):
		await physics_frame
	check(not is_instance_valid(bomb) and float(player.get("current_hp")) == 3.0, "destroying an armed cart cancels its blast")
	bomb = _spawn_cart_actor(room, "l3_bomb_cart", Vector2(182, 100))
	for frame: int in range(155):
		if not is_instance_valid(bomb) or bool(bomb.get("is_dead")):
			break
		await physics_frame
	check(float(player.get("current_hp")) == 1.0, "the full fuse detonates for two damage, remaining HP: %s" % player.get("current_hp"))
	await create_timer(1.0).timeout
	check(not is_instance_valid(bomb), "the detonated cart releases after its death animation")
	check(is_equal_approx(float(patient.get("current_hp")), injured), "the cart blast leaves nearby enemy HP intact")


## 每个机械敌人单独成队，核对最后一名演员仍会播放死亡表现。
func _machine_deaths(room: Node2D, unit_script: Script) -> void:
	var battle: Node = (load("res://scene/chapter4/chapter4_battle.gd") as Script).new()
	battle.set("enabled", false)
	room.add_child(battle)
	for id: String in ["l3_guard_cart", "l3_medic_cart", "l3_bomb_cart", "yaoguai"]:
		var unit: Node2D = unit_script.new() as Node2D
		unit.call("setup", "l3_squad_guard_cart3", "enemy", 9)
		unit.call("set_authored_roster", [id])
		unit.position = Vector2(500, 300)
		room.add_child(unit)
		var units: Array = battle.get("units") as Array
		units.append(unit)
		var actor: Node = (unit.get("members") as Array)[0]
		var sprite: AnimatedSprite2D = actor.get_node("AnimatedSprite2D") as AnimatedSprite2D
		if id != "yaoguai":
			check(sprite.sprite_frames.get_frame_texture(&"move", 0).get_size() == Vector2(96, 96) and sprite.sprite_frames.get_frame_count(&"death") == 3, id + " loads the 96px atlas and death frames")
		actor.call("_take_damage", 100.0, null, &"direct", true)
		battle.call("_prune_units")
		check(units.is_empty() and not unit.is_queued_for_deletion() and sprite.animation == &"death", id + " leaves live counts but keeps the death pose")
		var material: ShaderMaterial = sprite.material as ShaderMaterial
		check(bool(material.get_shader_parameter(&"bright_hit")) and bool(material.get_shader_parameter(&"blink_enabled")), id + " shows a bright hit flash")
		await create_timer(0.19).timeout
		check(is_instance_valid(actor) and not bool(material.get_shader_parameter(&"blink_enabled")), id + " clears the hit flash during its death sequence")
		await create_timer(0.35).timeout
		check(not is_instance_valid(actor) and not is_instance_valid(unit), id + " actor and formation release after death")

## 隔离动作测试复用门战演员与名册配置。
func _spawn_cart_actor(room: Node2D, id: String, point: Vector2) -> Node2D:
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	var actor: Node2D = (load("res://resources/enemies/common/chapter4_actor.gd") as Script).new() as Node2D
	actor.call("configure", catalog.call("actor_config", id), "enemy", null, Vector2.ZERO)
	actor.position = point
	room.add_child(actor)
	return actor


## 等房间里出现播放指定剧情的对白宿主（空串为临场单句）；超时返回 null。
func _dialogue_host(room: Node, story_id: String) -> Node:
	var deadline: int = Time.get_ticks_msec() + 6000
	while Time.get_ticks_msec() < deadline:
		for child: Node in room.get_children():
			if child.get_script() != null and (child.get_script() as Script).resource_path == "res://scene/systems/campaign_dialogue.gd" and not child.is_queued_for_deletion() and not bool(child.get("_closed")) and str(child.get("_story_id")) == story_id:
				return child
		await process_frame
	return null

## 第三层插曲：白名单逐行对上遭遇的原槽与名册、回报按第三层；第三层编制按第五层目录取阵型与类别；
## 每种主题在真实房间里强制命中，开战前改写本房波次副本，推进到该波后替换编队实际出兵并登记目标。
func _interlude_case() -> void:
	var interludes: Script = load("res://scene/systems/battle_interlude.gd")
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd")
	var c5: Script = load("res://resources/config/chapter5_unit_catalog.gd")
	check(str((catalog.call("template", "l3_phalanx_mixed6") as Dictionary).get("category", "")) == "strong_phalanx" and str((catalog.call("template", "l3_group_rhodes9") as Dictionary).get("formation", "")) == "grid", "layer 3 formations resolve shape and category")
	var by_theme: Dictionary = {}
	var rooms: Dictionary = {}
	for value: Variant in (interludes.call("config") as Dictionary)["candidates"]:
		var row: Dictionary = value as Dictionary
		if not bool(interludes.call("is_layer3_room", str(row["room"]))):
			continue
		rooms[str(row["room"])] = true
		check((interludes.call("validate_candidate", row) as Array).is_empty(), "layer 3 interlude row valid " + str(row["id"]))
		var encounter: Resource = load("res://resources/config/battle_layer3_%s.tres" % str(row["room"]).trim_prefix("l3_"))
		var wave: Dictionary = (encounter.get("waves") as Array)[int(row["wave"])] as Dictionary
		var slot: int = int(row["slot"])
		var templates: Array = (wave["gates"] as Dictionary).get(str(row["gate"]), []) as Array
		var rosters: Array = (wave["rosters"] as Dictionary).get(str(row["gate"]), []) as Array
		check(slot < templates.size() and str(templates[slot]) == str(row["replaces"]) and Array(rosters[slot]) == Array(c5.call("roster", str(row["replaces"]), 0)), "interlude slot matches the encounter " + str(row["id"]))
		if not by_theme.has(str(row["theme"])):
			by_theme[str(row["theme"])] = row
	check(rooms.size() == 8 and by_theme.size() == 3, "all eight layer 3 gate maps carry crossfire, weilong and Rhodes elite interludes")
	var plan: Dictionary = interludes.call("generate_plan", 3, "l3_normal_2", "normal", 0) as Dictionary
	check(int(interludes.call("reward_rules", 3)["ingots"]) == 6 and (str(plan["type"]) == "none" or int(plan["ingots"]) == 6), "layer 3 interludes pay the layer 3 reward")
	for theme: String in by_theme:
		var row: Dictionary = by_theme[theme]
		_begin()
		interludes.call("set_forced", {"candidate": str(row["id"])})
		var room: Node = await _enter("res://scene/battle/layer3/layer3_%s.tscn" % str(row["room"]).trim_prefix("l3_"))
		interludes.call("set_forced", {})
		var task: Node = room.get_node_or_null("BattleInterlude")
		var battle: Node = room.get_node("WaveSpawner")
		var override: Dictionary = battle.get("interlude_override") as Dictionary
		check(task != null and bool(task.get("gate_battle")) and str(override.get("template", "")) == str(row["template"]), "forced %s rewrites the room waves in %s" % [theme, row["room"]])
		if task == null:
			continue
		Engine.time_scale = 4.0
		var deadline: int = Time.get_ticks_msec() + 6000
		while Time.get_ticks_msec() < deadline and int(battle.get("_current_wave_index")) < 0:
			await process_frame
		if int(battle.get("_current_wave_index")) < 0:
			battle.call("_start_next_wave")
		var guard: int = 0
		while int(battle.get("_current_wave_index")) < int(row["wave"]) and guard < 8:
			battle.call("force_complete_current_wave")
			guard += 1
			await process_frame
		deadline = Time.get_ticks_msec() + 10000
		while Time.get_ticks_msec() < deadline and int(task.get("spawned_count")) == 0:
			await process_frame
		Engine.time_scale = 1.0
		var spawned: bool = false
		for unit: Node in battle.get("units"):
			spawned = spawned or str(unit.get("template_id")) == str(row["template"])
		check(spawned and int(task.get("spawned_count")) == int(task.get("expected_targets")) and str(task.call("state")) == "active", "%s formation deploys and registers its targets: %s" % [theme, str(task.call("summary"))])

## 第二层（第3章）Boss房出口进入第三层初始房；初始房按第三层路线开出口。
func _wiring_case() -> void:
	var state: Node = _begin()
	var heart: Node = await _enter("res://scene/chapter3/chapter3_heart.tscn")
	var heart_gate: Node = heart.get_node_or_null("LevelGate")
	check(heart_gate != null and str(heart_gate.get("next_level_path")) == LAYER3_START, "battle layer 2 Boss exit leads to layer 3")
	var start: Node = await _enter(LAYER3_START)
	var opening: Node = await _dialogue_host(start, "battle_layer3_intro")
	check(opening != null, "layer 3 start room opens with the road block, the men and the key")
	if opening != null:
		opening.call("_on_dialogue_finished")
	var briefing: Node = await _dialogue_host(start, "battle_layer3_gates")
	check(briefing != null, "layer 3 start room then explains the red and blue gates")
	if briefing != null:
		briefing.call("_on_dialogue_finished")
	var seen: Dictionary = state.get("campaign_dialogue_seen") as Dictionary
	check(bool(seen.get("battle_layer3_intro", false)) and bool(seen.get("battle_layer3_gates", false)), "layer 3 opening and gate briefing complete")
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
