## ===== 第五层Boss集团：真实成员、专用数值、伤害、生命周期与难图空降回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var CATALOG: Script = null ## autoload初始化后加载，避免提前解析Player依赖。
var UNIT: Script = null ## 延迟加载真实编队工厂。
const TOTALS: Dictionary = {"chen":11, "hoshiguma":7, "exusiai":9, "texas":13, "eyjafjalla":9, "angelina":11}
const ELITES: Dictionary = {"chen":0, "hoshiguma":4, "exusiai":4, "texas":8, "eyjafjalla":4, "angelina":0}
var room: Node2D = null

## 真实受击入口替身：接收原始伤害，不引入队员防御、无敌或死亡。
class HitProbe extends Node2D:
	var is_dead: bool = false
	var is_downed: bool = false
	var on_platform: bool = false
	var current_hp: float = 1000.0
	var received: Array[float] = []

	## 玩家与支援统一命中入口，记录原始伤害。
	func take_unit_damage(amount: float, _kind: StringName, _team: String) -> void:
		received.append(amount)

	## 不附加防御，令陈弱点比较有明确输入。
	func get_defense() -> float:
		return 0.0

	## 不附加法抗。
	func get_magic_resistance() -> float:
		return 0.0

## 测试外部攻击光环不改变第五层固有荆棘伤害。
class AuraProbe extends Node2D:
	var bonus: float = 0.0
	## 外部控制器可同时提供正负值。
	func boss_damage_bonus(_source: Node) -> float:
		return bonus

## 等待autoload后执行。
func _initialize() -> void:
	_run.call_deferred()

## 失败累计并保留具体检查名。
## 实际第五层瓦片和宽阔测试房，Boss/护卫共享同一地面路由。
func _new_room() -> void:
	if is_instance_valid(room):
		room.queue_free()
		await process_frame
	room = Node2D.new()
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "GroundTileMapLayer"
	ground.tile_set = load("res://resources/floor5_tileset.tres") as TileSet
	for y: int in range(40):
		for x: int in range(60):
			ground.set_cell(Vector2i(x,y), 0, Vector2i(0,4) if x == 0 or y == 0 or x == 59 or y == 39 else Vector2i(0,0))
	room.add_child(ground)
	root.add_child(room)
	current_scene = room
	await physics_frame

## 真实编队从场景创建Boss，冻结自主行动以检查入场数值。
func _spawn(id: String) -> Variant:
	var unit: Variant = UNIT.new()
	unit.setup(id, "enemy", 42)
	unit.position = Vector2(450,300)
	unit.goal_position = unit.position
	room.add_child(unit)
	unit.set_physics_process(false)
	for actor: Variant in unit.members:
		actor.set_physics_process(false)
	return unit

## 验证目录及原第四层资源未被第五层削弱污染。
func _test_catalog() -> void:
	var ids: Array = CATALOG.call("template_ids")
	_check(ids.size() == 6, "six distinct boss groups")
	for name: String in TOTALS:
		var id: String = "c5_boss_" + name + "_group"
		var roster: Array = CATALOG.call("roster", id)
		_check(roster.size() == int(TOTALS[name]), name + " exact roster size")
		_check(str(roster[0]) == "enemy_" + name, name + " real boss first")
		var elite_count: int = 0
		for actor: Variant in roster:
			if str(actor).ends_with("_elite"):
				elite_count += 1
		_check(elite_count == int(ELITES[name]), name + " elites counted within total")
		_check(Array(load("res://resources/config/chapter5_unit_catalog.gd").call("roster",id,0)) == roster, name + " resolves through floor5 catalog")
		_check(not load("res://resources/config/chapter4_unit_catalog.gd").call("template",id).is_empty(), name + " resolves through shared template lookup")
	var chen: Resource = load(EnemyPaths.config_path("enemy_chen")) as Resource
	var hoshi: Resource = load(EnemyPaths.config_path("enemy_hoshiguma")) as Resource
	_check(chen.max_hp == 250 and is_equal_approx(chen.defense,2.0), "chapter4 Chen base stats")
	_check(hoshi.max_hp == 380 and is_equal_approx(hoshi.defense,2.5), "chapter4 Hoshiguma base stats")

## 六组均真实实例化；杀Boss不误清护卫，全部死亡才结束编队。
func _test_groups() -> void:
	for name: String in TOTALS:
		await _new_room()
		var unit: Variant = _spawn("c5_boss_" + name + "_group")
		var boss: Variant = unit.get("boss")
		_check(unit.members.size() == int(TOTALS[name]), name + " every member instantiated")
		_check(boss != null and unit.members.has(boss), name + " owns real boss")
		if boss == null:
			continue
		_check(boss.get("_ground_routes") != null, name + " boss has real room navigation")
		if name in ["chen", "hoshiguma"]:
			boss.call("finish_arrival")
			_check(int(boss.get("phase")) == 2 and not bool(boss.get("shared_pool")), name + " phase2 independent hp")
			_check(is_equal_approx(boss.current_hp,250.0 if name == "chen" else 350.0), name + " hp")
			_check(is_equal_approx(boss.get_defense(),2.0 if name == "chen" else 2.5), name + " defense")
			_test_damage(unit,boss,name)
		else:
			_check(boss.get_script() == load("res://resources/enemies/common/operator_boss.gd"), name + " retains OperatorBoss attack module")
		for actor: Variant in unit.members:
			if actor == boss:
				continue
			_check(is_equal_approx(actor.get_defense(),actor.config.defense), name + " escort receives no aura")
		boss.call("_die")
		_check(unit.alive_members().size() == int(TOTALS[name])-1, name + " boss death leaves escorts alive")
		unit.call("_physics_process",0.01)
		_check(not bool(unit.get("_defeated")), name + " escorts keep formation alive")
		for actor: Variant in unit.members:
			if is_instance_valid(actor):
				actor.is_dead = true
		unit.call("_physics_process",0.01)
		_check(bool(unit.get("_defeated")), name + " complete formation death is counted")

## 实际挥砍、剑气、旋盾与荆棘分别核对各自基础伤害。
func _test_damage(unit: Variant, boss: Variant, name: String) -> void:
	var probe: HitProbe = HitProbe.new()
	room.add_child(probe)
	probe.global_position = boss.global_position + Vector2(20,0)
	probe.add_to_group("player")
	boss.set("facing",Vector2.RIGHT)
	boss.call("_resolve_swing")
	_check(not probe.received.is_empty() and is_equal_approx(probe.received.back(),2.5 if name == "chen" else 1.5), name + " melee reduced by 0.5")
	var effect: Node2D = unit.boss_spawn_effect(boss, "dragon" if name == "chen" else "shield") as Node2D
	_check(effect != null and float(effect.get("lifetime")) == (10.0 if name == "chen" else 8.0), name + " real skill lifetime")
	effect.call("_damage_target",probe)
	_check(is_equal_approx(probe.received.back(), 2.5 if name == "chen" else 2.0), name + " real skill hit damage")
	unit.boss_cancel_skills(boss)
	if name == "hoshiguma":
		boss.set("thorns_left",3.0)
		boss.call("receive_boss_damage",1.0,probe,&"spell",true)
		_check(is_equal_approx(probe.received.back(),0.5), "Hoshiguma reflection reduced by 0.5")
		var aura: AuraProbe = AuraProbe.new()
		room.add_child(aura)
		boss.set("controller", aura)
		for bonus: float in [1.0, -1.0]:
			aura.bonus = bonus
			var hits_before: int = probe.received.size()
			boss.call("receive_boss_damage", 1.0, probe, &"spell", true)
			_check(probe.received.size() == hits_before + 1 and is_equal_approx(probe.received.back(), 0.5), "fifth thorns fixed0.5 with external aura " + str(bonus))
		boss.set("controller", unit)
		aura.free()
	probe.free()

## 猎犬在真实物理帧中围着德克萨斯移动，不仅更新环形出生位置。
func _test_orbit() -> void:
	await _new_room()
	var unit: Variant = _spawn("c5_boss_texas_group")
	var boss: Variant = unit.get("boss")
	var hounds: Array = []
	var before: Array[Vector2] = []
	for actor: Variant in unit.members:
		if actor.name.contains("hound"):
			hounds.append(actor)
			before.append(actor.global_position)
			actor.set_physics_process(true)
	_check(hounds.size() == 4, "four orbiting elite hounds")
	unit.set_physics_process(true)
	for index: int in range(60):
		await physics_frame
	var moved: int = 0
	for index: int in range(hounds.size()):
		if hounds[index].global_position.distance_to(before[index]) > 4.0:
			moved += 1
	_check(moved >= 3, "hounds actually move around stationary Texas: %d" % moved)
	_check(is_instance_valid(boss) and not boss.is_dead, "orbit does not damage owner")
	unit.set_physics_process(false)
	for hound: Node2D in hounds:
		hound.set_physics_process(false)
	unit.set("orbit_angle",float(unit.get("orbit_angle"))+PI*0.5)
	var hound: Variant = hounds[0]
	var goal: Vector2 = unit.call("mission_goal",hound) as Vector2
	var toward: Vector2 = hound.global_position.direction_to(goal)
	var target: HitProbe = HitProbe.new()
	room.add_child(target)
	target.global_position = hound.global_position + Vector2(160,0)
	target.add_to_group("player")
	hound.set("combat_target",target)
	hound.set("_scan_left",100.0)
	hound.set("_combat_approach",hound.global_position-toward*80.0)
	hound.set("nav_path",PackedVector2Array())
	hound.call("_physics_process",1.0/60.0)
	_check(hound.velocity.dot(toward)>0.0,"combat approach cannot override hound orbit mission")
	target.free()


## 真实第五层战场工厂也选择Boss编队，而不是普通演员替身。
func _test_factory() -> void:
	await _new_room()
	var battle: Variant = load("res://scene/chapter5/chapter5_battle.gd").new()
	room.add_child(battle)
	battle.set("_room",room)
	var unit: Variant = battle.call("_spawn_unit","c5_boss_exusiai_group","enemy",Vector2(400,250))
	_check(unit.get_script() == UNIT, "floor5 battle selects boss factory")
	_check(unit.alive_members().size() == 9 and battle.hostile_actors() == 9, "budget includes boss plus all escorts")

## 真实七张地图、真实门口：全体地面成员的身体形状不得压墙或高台。
func _test_map_spawns() -> void:
	for id: String in ["hard_1","hard_2","hard_3","hard_4","extreme_1","extreme_2","extreme_3"]:
		if is_instance_valid(room):
			room.queue_free()
			await process_frame
		room = (load("res://scene/chapter5/chapter5_" + id + ".tscn") as PackedScene).instantiate() as Node2D
		root.add_child(room)
		current_scene = room
		var battle: Variant = room.get_node("WaveSpawner")
		battle.enabled = false
		battle.set_process(false)
		for member: Node in get_nodes_in_group("player"):
			member.set_physics_process(false)
		await physics_frame
		for wave: Dictionary in room.get("encounter").get("waves"):
			for gate_id: String in wave["gates"]:
				for template_id: String in wave["gates"][gate_id]:
					if not template_id.begins_with("c5_boss_"):
						continue
					var gate: Node2D = room.get_node(gate_id) as Node2D
					var at: Vector2 = gate.global_position + (gate.get("spawn_offset") as Vector2)
					var unit: Variant = battle.call("_spawn_unit",template_id,"enemy",at,gate_id)
					unit.set_physics_process(false)
					for actor: Node2D in unit.members:
						actor.set_physics_process(false)
						if actor.get("is_air") == true:
							continue
						var body: CollisionShape2D = actor.get_node_or_null("CollisionShape2D") as CollisionShape2D
						if body == null:
							continue
						var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
						query.shape = body.shape
						query.transform = body.global_transform
						query.collision_mask = 1 | 16
						query.collide_with_areas = false
						_check(room.get_world_2d().direct_space_state.intersect_shape(query,1).is_empty(), id + " " + template_id + " spawn body clear " + str(actor.name) + " @" + str(actor.global_position))
					unit.queue_free()
					await process_frame

## 实例化真实第五层地图，冻结自动战斗，只手动推进空降调度。
func _open_map(id: String) -> Variant:
	if is_instance_valid(room):
		room.queue_free()
		await process_frame
	room = (load("res://scene/chapter5/chapter5_" + id + ".tscn") as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	var battle: Variant = room.get_node("WaveSpawner")
	battle.enabled = false
	battle.set_process(false)
	for member: Node in get_nodes_in_group("player"):
		member.set_physics_process(false)
	await physics_frame
	return battle

## 推进空降调度若干秒（每步0.1秒），返回本次是否新增落地。
func _drive_drops(battle: Variant, seconds: float) -> bool:
	var drops: Variant = battle.get("boss_drops")
	var before: int = int(drops.get("landed"))
	for step: int in range(int(seconds * 10.0)):
		drops.call("step", 0.1)
		await process_frame
	return int(drops.get("landed")) > before

## 已落地的空降集团。
func _dropped_units(battle: Variant) -> Array:
	var result: Array = []
	for unit: Variant in battle.get("units"):
		if is_instance_valid(unit) and unit.has_meta(&"chapter5_boss_drop"):
			result.append(unit)
	return result

## 难图／高难：Boss集团登记为空降、出波跳过；门失守与波次触发、落点不在红门保护区。
func _test_drops() -> void:
	var expected: Dictionary = {"hard_1": 1, "hard_2": 1, "hard_3": 1, "hard_4": 1, "extreme_1": 2, "extreme_2": 2, "extreme_3": 2}
	for id: String in expected:
		var battle: Variant = await _open_map(id)
		var drops: Variant = battle.get("boss_drops")
		var plan: Array = drops.get("plan")
		_check(plan.size() == int(expected[id]), id + " registers every boss group as an airdrop (%d)" % plan.size())
		for entry: Dictionary in plan:
			_check(bool(drops.call("owns", str(entry["template"]))), id + " wave deployment skips " + str(entry["template"]))
		_check(str(drops.call("trigger_reason", 0)).is_empty(), id + " no airdrop before wave 3 or two lost gates")
	## 难图：第2扇蓝门失守即空降到失守门附近，并去夺回该门。
	var hard: Variant = await _open_map("hard_1")
	var hard_drops: Variant = hard.get("boss_drops")
	var lost: Array[String] = []
	for door: Variant in room.get("door_list"):
		if bool(door.get("initial_blue")) and lost.size() < 2:
			door.set("captured", true)
			hard_drops.call("note_gate_lost", str(door.get("gate_id")))
			lost.append(str(door.get("gate_id")))
	_check(str(hard_drops.call("trigger_reason", 0)) == "gate", "hard: second lost blue gate triggers the airdrop")
	_check(await _drive_drops(hard, 4.0), "hard: boss group lands after the sky descent")
	var landed: Array = _dropped_units(hard)
	_check(landed.size() == 1 and str(landed[0].get("template_id")) == "c5_boss_eyjafjalla_group", "hard: exactly the planned boss group landed")
	if landed.size() == 1:
		_check(str(landed[0].get_meta(&"chapter5_source", "")) == "boss_drop", "hard: airdrop tagged boss_drop")
		_check(str(landed[0].get("response_gate_id")) == lost[1], "hard: gate-triggered airdrop goes to retake the lost gate")
		var placement: Variant = hard_drops.get("placement")
		_check(str(placement.call("members_check", landed[0].members)).is_empty(), "hard: every member outside red zones and walls")
	_check(not bool(hard_drops.call("pending")), "hard: nothing left to drop")
	## 难图出波：Boss槽不随第5波出兵。
	hard.set("_current_wave_index", 3)
	hard.call("_advance_planned_wave")
	hard.call("_deploy_wave")
	var wave_bosses: int = 0
	for unit: Variant in hard.get("units"):
		if is_instance_valid(unit) and str(unit.get_meta(&"chapter5_source", "")) == "wave" and str(unit.get("template_id")).begins_with("c5_boss_"):
			wave_bosses += 1
	_check(wave_bosses == 0, "hard: wave 5 no longer sends the boss group through a blue gate")
	## 高难：第3波开始降第一个，第5波开始才降第二个。
	var extreme: Variant = await _open_map("extreme_1")
	var extreme_drops: Variant = extreme.get("boss_drops")
	for member: Node in get_nodes_in_group("player"):
		member.set_physics_process(false)
	extreme.set("_current_wave_index", 2)
	_check(str(extreme_drops.call("trigger_reason", 0)) == "wave", "extreme: wave 3 triggers the first airdrop")
	_check(await _drive_drops(extreme, 4.0), "extreme: first boss group lands")
	_check(int(extreme_drops.get("landed")) == 1, "extreme: second airdrop waits")
	extreme.set("_current_wave_index", 3)
	_check(not await _drive_drops(extreme, 1.0), "extreme: wave 4 does not trigger the second airdrop")
	extreme.set("_current_wave_index", 4)
	_check(await _drive_drops(extreme, 4.0), "extreme: wave 5 triggers the second airdrop")
	var pair: Array = _dropped_units(extreme)
	_check(pair.size() == 2 and str(pair[0].get("template_id")) == "c5_boss_chen_group" and str(pair[1].get("template_id")) == "c5_boss_hoshiguma_group", "extreme: two airdrops follow the original wave order")
	## 高难：第4扇蓝门失守同样可提前触发第二次。
	var early: Variant = await _open_map("extreme_2")
	var early_drops: Variant = early.get("boss_drops")
	early.set("_current_wave_index", 2)
	await _drive_drops(early, 4.0)
	var gates: int = 0
	for door: Variant in room.get("door_list"):
		if bool(door.get("initial_blue")) and gates < 4:
			early_drops.call("note_gate_lost", str(door.get("gate_id")))
			gates += 1
	_check(str(early_drops.call("trigger_reason", 1)) == "gate", "extreme: fourth lost blue gate triggers the second airdrop")
	## 全占门暂停：在途虚影撤回，不落地。
	var hold: Variant = await _open_map("hard_2")
	hold.set("_current_wave_index", 2)
	var hold_drops: Variant = hold.get("boss_drops")
	hold_drops.call("step", 0.1)
	var started: bool = not (hold_drops.get("job") as Dictionary).is_empty()
	for door: Variant in room.get("door_list"):
		if bool(door.get("initial_blue")):
			door.set("captured", true)
	hold.set("full_capture_hold", true)
	await _drive_drops(hold, 3.0)
	_check(started and (hold_drops.get("job") as Dictionary).is_empty() and int(hold_drops.get("landed")) == 0, "full capture cancels the in-flight airdrop")

## 顺序执行，保持测试房隔离。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	CATALOG = load("res://resources/config/chapter5_boss_catalog.gd") as Script
	UNIT = load("res://scene/chapter5/chapter5_boss_unit.gd") as Script
	_test_catalog()
	await _test_groups()
	await _test_orbit()
	await _test_factory()
	await _test_map_spawns()
	await _test_drops()
	room.queue_free()
	await process_frame
	root.get_node("AudioManager").call("stop_bgm")
	for settle: int in range(6):
		for audio: Node in root.find_children("*","AudioStreamPlayer",true,false)+root.find_children("*","AudioStreamPlayer2D",true,false):
			audio.call("stop")
			audio.set("stream",null)
		await process_frame
	print("CHAPTER5_BOSS_GROUPS checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
