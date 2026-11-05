extends "res://_tools/tests/support/test_harness.gd"

## ===== 实际二层地图的生命倍率、碎骨弱怪掉落与清波登记 =====
var _drop_events: Array[Resource] = [] ## 真实加入房间的道具配置，独立于自动拾取计数。

## 等待autoload可用再加载正式场景。
func _initialize() -> void:
	call_deferred("_run")

## 失败同时反映在日志与退出码。
## 从真实场景入树信号记录掉落实体，既不代调死亡回调也不改生产掉率。
func _observe_room_child(child: Node) -> void:
	var child_script: Script = child.get_script() as Script
	if child_script != null and child_script.resource_path == "res://scene/items/pickup.gd":
		_drop_events.append(child.get("config") as Resource)
		print("SUPPLY_DROP_CREATED: ", child.get("config").resource_path)

## 等待真实死亡动画释放，掉落仍由实际敌人死亡回调执行。
func _wait_death(reference: WeakRef) -> void:
	var elapsed: float = 0.0
	while reference.get_ref() != null and elapsed < 3.0:
		await create_timer(0.05).timeout
		elapsed += 0.05
	_check(reference.get_ref() == null, "敌人自然播完死亡动画释放")

## 真实竞技场出生、受击、必掉补给与最后一只弱怪阻止胜利。
func _run() -> void:
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	change_scene_to_file("res://scene/floor2/floor2_arena.tscn")
	await scene_changed
	for index: int in range(6):
		await process_frame
	var room: Node2D = current_scene as Node2D
	var ui: Node = room.get_node("UI")
	if bool(ui.get("level_intro_playing")):
		await ui.level_intro_finished
	await process_frame
	await physics_frame
	await process_frame
	room.child_entered_tree.connect(_observe_room_child)
	var spawner: Node = room.get_node("WaveSpawner")
	spawner.set_process(false)
	var manager: Node = room.get_node("MainlineSquad")
	manager.set_process(false)
	manager.set_physics_process(false)
	manager.get("_barks").call("set_enabled", false)
	for ai: Node in manager.get("_ais"):
		ai.set("enabled", false)
		ai.set_physics_process(false)
	for member: Node2D in manager.get("members"):
		member.set_physics_process(false)
		member.position = Vector2(248, 248)
	_check((manager.get("members") as Array).size() == 2, "第二层终点继续保持双人队")
	_check(float(room.get_meta(&"ordinary_enemy_hp_multiplier")) == 1.25, "实际竞技场设置二层生命倍率")
	for guard: Node in get_nodes_in_group(&"initial_guard"):
		_check(int(guard.get("max_hp")) == 10, "驻守术士8基础生命应用1.25倍率得到10")
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	await process_frame
	var paths: Array[String] = ["enemy_floor2_basic", "enemy_floor2_shelled", "enemy_fast_floor2", "enemy_floor2_bomber", "enemy_reunion_hound", "enemy_reunion_soldier", "enemy_reunion_scavenger", "enemy_reunion_rioter", "enemy_reunion_caster", "enemy_reunion_rioter_elite", "enemy_reunion_caster_elite"]
	for name: String in paths:
		var path: String = EnemyPaths.scene_path(name)
		if name == "enemy_fast_floor2":
			path = "res://resources/enemies/reunion/enemy_floor2_fast.tscn"
		var packed: PackedScene = load(path) as PackedScene
		var enemy: Node2D = packed.instantiate() as Node2D
		var config: Resource = enemy.get("config") as Resource
		var base: int = int(config.get("max_hp"))
		var elite: bool = bool(config.get("is_elite"))
		## 房间可按敌种覆盖基础生命（如猎狗），覆盖只在实例上生效，共享配置不变。
		var overrides: Dictionary = room.get_meta(&"enemy_base_hp_overrides", {}) as Dictionary
		var room_base: int = int(overrides.get(config.resource_path.get_file().get_basename(), base))
		var expected: int = roundi(float(room_base) * float(config.get("elite_hp_multiplier"))) if elite else ceili(float(room_base) * 1.25)
		enemy.position = Vector2(248, 72)
		room.add_child(enemy)
		enemy.set_physics_process(false)
		_check(int(enemy.get("max_hp")) == expected and int(enemy.get("current_hp")) == expected, name + "实际出生生命")
		_check(int(config.get("max_hp")) == base, name + "共享基础配置不被改写")
		enemy.queue_free()
	await process_frame
	var boss: Node2D = load("res://resources/enemies/sarkaz/enemy_skullshatterer.tscn").instantiate() as Node2D
	boss.position = Vector2(248, 104)
	room.add_child(boss)
	boss.set_physics_process(false)
	spawner.call("register_existing_enemy", boss)
	var supply: Node = boss.get_node_or_null("BossSupply")
	_check(supply != null and int(boss.get("max_hp")) == 164, "碎骨164生命并装配正式补给组件")
	if supply == null:
		quit(1)
		return
	supply.set_physics_process(false)
	supply.call("_physics_process", 0.02)
	_check(int(supply.get("_spawned")) == 2 and room.has_node("SkullSupply1") and room.has_node("SkullSupply2"), "第一阶段一次出两只补给弱怪")
	var first: Node2D = room.get_node("SkullSupply1") as Node2D
	var second: Node2D = room.get_node("SkullSupply2") as Node2D
	for weak: Node2D in [first, second]:
		weak.set_physics_process(false)
		_check(int(weak.get("max_hp")) == 5 and weak in spawner.get("_alive_enemies"), "弱怪5HP且登记真实波次")
	_check(first.position == Vector2(232, 56) and second.position == Vector2(328, 344), "首阶段弱怪在两侧原红门分散出现")
	var first_config: Resource = first.get("config") as Resource
	_check(first_config != load("res://resources/enemies/common/enemy_reward.tres") and int((load("res://resources/enemies/common/enemy_reward.tres") as Resource).get("max_hp")) == 3, "补给参数仅修改独立副本")
	_check(float(first_config.get("pickup_drop_chance")) == 1.0 and (first_config.get("pickup_drop_configs") as Array).size() == 3, "弱怪必掉回血护盾移速之一")
	supply.call("_physics_process", 120.0)
	_check(int(supply.get("_spawned")) == 2, "阶段内反复检查不会刷新第三只")
	boss.call("_take_damage", 58)
	_check(int(boss.get("_boss_phase")) == 1, "真实伤害在106HP进入第二阶段")
	supply.call("_physics_process", 0.02)
	var third: Node2D = room.get_node("SkullSupply3") as Node2D
	var fourth: Node2D = room.get_node("SkullSupply4") as Node2D
	for weak: Node2D in [third, fourth]:
		weak.set_physics_process(false)
	var common_caster: Node2D = room.get_node("SkullCaster1") as Node2D
	common_caster.set_physics_process(false)
	_check(int(supply.get("_spawned")) == 5 and is_instance_valid(first) and is_instance_valid(second), "第二阶段两只弱怪加一名术士")
	_check(int(common_caster.get("max_hp")) == 10 and not room.has_node("SkullCaster2"), "二阶段仅出一名10HP普通术士，强化术士尚未出现")
	_check(third.position == Vector2(424, 152) and fourth.position == Vector2(40, 152), "二阶段补给从左右红门进入")
	boss.call("_take_damage", 50)
	_check(int(boss.get("_boss_phase")) == 2, "真实伤害在57HP进入第三阶段")
	supply.call("_physics_process", 0.02)
	var state_caster: Node2D = room.get_node("SkullCaster2") as Node2D
	for caster: Node2D in [state_caster, common_caster]:
		caster.set_physics_process(false)
		_check(int(caster.get("max_hp")) == 10 and int(caster.get("role")) == 4, "二/三阶段各一名真实普通术士且应用25%生命倍率")
		_check(caster in spawner.get("_alive_enemies"), "两名术士均计入原清场生命周期")
	_check(int(supply.get("_spawned")) == 6 and is_instance_valid(third), "三阶段仅新增强化术士，二阶段术士和旧弱怪可继续留场")
	var state_config: Resource = state_caster.get("config") as Resource
	var state_pool: Array = state_config.get("pickup_drop_configs") as Array
	var common_config: Resource = common_caster.get("config") as Resource
	_check(float(state_config.get("pickup_drop_chance")) == 1.0 and state_pool.size() == 1 and state_pool[0] == load("res://resources/pickups/pickup_spiral.tres"), "指定术士100%掉状态强化，非随机抽取")
	_check(float(common_config.get("pickup_drop_chance")) == 1.0 and (common_config.get("pickup_drop_configs") as Array) == (first_config.get("pickup_drop_configs") as Array), "另一术士100%掉共通补给")
	_check((load("res://resources/enemies/reunion/enemy_reunion_caster.tres") as Resource).get("pickup_drop_chance") != 1.0, "共享术士配置掉落率没有被改写")
	state_caster.position = Vector2(248, 184)
	state_caster.set("_cooldown", 0.0)
	await physics_frame
	await process_frame
	state_caster.call("_physics_process", 0.01)
	_check(float(state_caster.get("_windup")) > 0.0, "补给术士仍可按原技能锁定玩家并蓄力施法")
	## 施法断言完成后把全部拾取者移远；保留真实动画与道具节点的正常处理。
	for member: Node2D in manager.get("members"):
		member.set_physics_process(false)
		member.position = Vector2(-1000, -1000)
	await physics_frame
	await process_frame
	_check(state_caster.can_process() and (state_caster.get("animated_sprite") as AnimatedSprite2D).can_process(), "死亡前真实术士和动画均可处理")
	var events_before: int = _drop_events.size()
	var before: int = get_nodes_in_group(&"pickup").size()
	var ref: WeakRef = weakref(state_caster)
	state_caster.call("_take_damage", 10)
	await _wait_death(ref)
	var pickups: Array[Node] = get_nodes_in_group(&"pickup")
	_check(_drop_events.size() == events_before + 1 and _drop_events.back() == load("res://resources/pickups/pickup_spiral.tres"), "场景入树信号确认指定术士恰好生成一个状态道具")
	_check(pickups.size() == before + 1 and pickups.back().get("config") == load("res://resources/pickups/pickup_spiral.tres"), "真实击杀指定术士自然掉出状态强化")
	supply.call("_physics_process", 120.0)
	_check(int(supply.get("_spawned")) == 6, "术士死亡也不会补刷同一阶段")
	events_before = _drop_events.size()
	before = get_nodes_in_group(&"pickup").size()
	ref = weakref(first)
	first.call("_take_damage", 5)
	await _wait_death(ref)
	pickups = get_nodes_in_group(&"pickup")
	_check(_drop_events.size() == events_before + 1 and _drop_events.back() in (first_config.get("pickup_drop_configs") as Array), "场景入树信号确认弱怪恰好生成一个共通补给")
	_check(pickups.size() == before + 1 and pickups.back().get("config") in (first_config.get("pickup_drop_configs") as Array), "真实击败弱怪继续自然掉落共通补给")
	spawner.set("_current_wave_index", 5)
	spawner.set("_state", 3)
	var boss_ref: WeakRef = weakref(boss)
	boss.call("_take_damage", 999)
	supply.call("_physics_process", 120.0)
	_check(int(supply.get("_spawned")) == 6, "Boss击败后停止所有阶段新增")
	await _wait_death(boss_ref)
	spawner.call("_process", 0.02)
	_check(int(spawner.get("_state")) == 3 and int(spawner.get("_current_wave_index")) == 5, "Boss倒下但弱怪和术士未清时不提前结算")
	for enemy: Node in get_nodes_in_group(&"enemy"):
		if enemy.get_meta(&"boss_supply", false):
			enemy.call("_take_damage", 999)
	var left: float = 0.0
	while not get_nodes_in_group(&"enemy").is_empty() and left < 3.0:
		await create_timer(0.05).timeout
		left += 0.05
	_check(get_nodes_in_group(&"enemy").is_empty(), "所有残余增援自然播完死亡并清除")
	spawner.call("_process", 0.02)
	_check(int(spawner.get("_state")) == 0 and int(spawner.get("_current_wave_index")) == 6, "全部弱怪和术士清除后正常完成终点")
	change_scene_to_file("res://scene/floor1/floor1_0.tscn")
	await scene_changed
	var original: Node2D = load("res://resources/enemies/common/enemy_basic.tscn").instantiate() as Node2D
	current_scene.add_child(original)
	original.set_physics_process(false)
	_check(int(original.get("max_hp")) == 3, "第一层复用原敌人仍为3生命")
	current_scene.queue_free()
	await process_frame
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	await create_timer(0.3).timeout
	print("FLOOR2_SQUAD_BALANCE_%s: checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)
