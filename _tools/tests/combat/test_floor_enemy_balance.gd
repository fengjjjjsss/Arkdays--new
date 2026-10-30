## ===== 第四层基础数值与第五层敌方环境加值回归 =====
extends "res://_tools/tests/support/test_harness.gd"

const BASE_HP: Dictionary = {"rhodes_melee":14, "rhodes_defender":18, "rhodes_sniper":12, "rhodes_caster":14, "police_melee":16, "police_ranged":14, "armored_car":38, "helicopter":54, "arts_master":22, "weilong":16, "yaoguai":3}
const ELITE_HP: Dictionary = {"rhodes_melee_elite":18, "rhodes_defender_elite":23, "rhodes_sniper_elite":15, "rhodes_caster_elite":18, "armored_car_elite":48, "helicopter_elite":68, "rhodes_elite":18, "c5_armored_car_elite":48, "c5_helicopter_elite":68}
var room: Node2D = null ## 当前隔离战场。
var field: Script = null ## 延迟读取工具工厂，等待autoload初始化。
var catalog: Script = null ## 真实共享编队目录。

## 等待autoload完成后执行测试。
func _initialize() -> void:
	_run.call_deferred()

## 失败时输出具体演员和结算阶段。
## 新建真实地面夹具，环境只由房间meta提供。
func _new_room(boost: bool) -> void:
	if is_instance_valid(room):
		room.queue_free()
		await process_frame
	room = field.call("build", self) as Node2D
	if boost:
		room.set_meta(&"enemy_hp_bonus", 4)
		room.set_meta(&"enemy_defense_bonus", 0.5)
		room.set_meta(&"enemy_magic_resistance_bonus", 0.5)

## 创建真实演员，配置原样来自目录，禁止改共享资源。
func _actor(id: String, faction: String = "enemy", parent: Node = null) -> Variant:
	var actor: Variant = load("res://resources/enemies/common/chapter4_actor.gd").new()
	actor.name = "Balance_" + id
	actor.position = Vector2(320, 240)
	actor.configure(catalog.call("actor_config", id), faction, null, Vector2.ZERO)
	(parent if parent != null else room).add_child(actor)
	actor.set_physics_process(false)
	return actor

## 记录实际初始化数值，防御和法抗都走公开战斗入口。
func _stats(actor: Variant) -> Array:
	return [actor.max_hp, actor.current_hp, actor.get_defense(), actor.get_magic_resistance()]

## 同一基础在第五层只加一次，且加防/法抗确实参与实际受伤结算。
func _assert_boost(actor: Variant, baseline: Array, label: String) -> void:
	_check(actor.max_hp == int(baseline[0]) + 4, label + " max hp +4 after scaling")
	_check(is_equal_approx(actor.current_hp, float(baseline[1]) + 4.0), label + " starts full +4 hp")
	_check(is_equal_approx(actor.get_defense(), float(baseline[2]) + 0.5), label + " defense +0.5")
	_check(is_equal_approx(actor.get_magic_resistance(), float(baseline[3]) + 0.5), label + " magic resistance +0.5")
	_check(is_equal_approx(actor.resolve_received_damage(100.0), 100.0 - actor.get_defense()), label + " physical damage consumes bonus")
	_check(is_equal_approx(actor.resolve_received_damage(100.0, &"spell"), CombatRules.damage_after_magic_resistance(100.0, actor.get_magic_resistance())), label + " spell damage consumes bonus")
	actor.status.apply_break(1)
	_check(is_equal_approx(actor.get_defense(), maxf(0.0, float(baseline[2]) + 0.5 - actor.status.defense_reduction())), label + " reduction after added defense")
	actor.set("_arts_shred", 0.25)
	actor.set("_spell_penetration", 0.5)
	_check(is_equal_approx(actor.get_magic_resistance(), maxf(0.0, float(baseline[3]) + 0.5 - 0.75)), label + " shred and penetration after added resistance")

## 普通/精英/第五层新增兵种和支援逐个做有无环境对照。
func _test_actors() -> void:
	var snapshots: Dictionary = {}
	var configs: Dictionary = {}
	var ids: Array = BASE_HP.keys() + ELITE_HP.keys() + ["c5_police_mortar", "c5_rhodes_defender_elite", "c5_hound_elite", "c5_support_mortar", "support_placeholder"]
	await _new_room(false)
	for id: String in ids:
		var actor: Variant = _actor(id)
		snapshots[id] = _stats(actor)
		configs[id] = [actor.config.max_hp, actor.config.defense, actor.config.magic_resistance]
		if BASE_HP.has(id):
			_check(actor.max_hp == int(BASE_HP[id]), id + " fourth floor base hp")
		if id in ["rhodes_caster", "rhodes_caster_elite"]:
			_check(is_equal_approx(actor.get_magic_resistance(), 2.0), id + " fourth floor resistance2")
			_check(is_equal_approx(actor.config.attack_damage, 1.5 if id == "rhodes_caster" else 2.0), id + " attack unchanged")
			var hp_before: float = actor.current_hp
			actor.take_unit_damage(5.0, &"spell", "support")
			_check(is_equal_approx(hp_before - actor.current_hp, 3.0), id + " actual spell5 loses3 hp")
		if ELITE_HP.has(id):
			_check(actor.max_hp == int(ELITE_HP[id]), id + " elite 1.25 roundi hp")
		if id.ends_with("_elite") and not id.begins_with("c5_") and id != "rhodes_elite":
			var base: Resource = catalog.call("actor_config", id.trim_suffix("_elite")) as Resource
			_check(is_equal_approx(float(actor.config.get("attack_damage")), ceilf(float(base.get("attack_damage")) * 1.2 * 2.0) / 2.0), id + " elite attack half-step ceiling")
		actor.free()
	var placeholder: Resource = load(EnemyPaths.config_path("chapter4_rhodes_elite_placeholder")) as Resource
	_check(int(placeholder.get("max_hp")) == 14, "legacy elite resource base hp14")
	await _new_room(true)
	for id: String in ids:
		var actor: Variant = _actor(id)
		_assert_boost(actor, snapshots[id] as Array, id)
		if id in ["rhodes_caster", "rhodes_caster_elite"]:
			_check(actor.max_hp == (18 if id == "rhodes_caster" else 22), id + " fifth floor exact hp")
			actor.set("_arts_shred", 0.0)
			actor.set("_spell_penetration", 0.0)
			_check(is_equal_approx(actor.get_magic_resistance(), 2.5), id + " fifth floor resistance2.5")
			var hp_before: float = actor.current_hp
			actor.take_unit_damage(5.0, &"spell", "support")
			_check(is_equal_approx(hp_before - actor.current_hp, 2.5), id + " boosted actual spell5 loses2.5 hp")
		var original: Array = configs[id]
		_check([actor.config.max_hp, actor.config.defense, actor.config.magic_resistance] == original, id + " shared config not polluted")
		actor.free()
	var support_base: Array = []
	await _new_room(false)
	var support: Variant = _actor("support_placeholder", "support")
	support_base = _stats(support)
	support.free()
	await _new_room(true)
	for faction: String in ["support", "neutral"]:
		support = _actor("support_placeholder", faction)
		_check(_stats(support) == support_base, faction + " excluded from every room bonus")
		support.free()
	var holder: Node2D = Node2D.new()
	holder.set_meta(&"enemy_hp_bonus", 9)
	holder.set_meta(&"enemy_defense_bonus", 1.5)
	holder.set_meta(&"enemy_magic_resistance_bonus", 2.5)
	room.add_child(holder)
	var nested: Variant = _actor("rhodes_melee", "enemy", holder)
	_check(nested.max_hp == 23, "nearest ancestor hp replaces outer value")
	_check(is_equal_approx(nested.get_defense(), float((snapshots["rhodes_melee"] as Array)[2]) + 1.5), "nearest ancestor defense no double stack")
	_check(is_equal_approx(nested.get_magic_resistance(), float((snapshots["rhodes_melee"] as Array)[3]) + 2.5), "nearest ancestor resistance no double stack")

## 房间倍率与藏品倍率先结算，环境固定生命最后相加。
func _test_scaling_order() -> void:
	await _new_room(true)
	room.set_meta(&"ordinary_enemy_hp_multiplier", 1.5)
	var actor: Variant = load("res://resources/enemies/common/chapter4_actor.gd").new()
	var data: Variant = catalog.call("actor_config", "rhodes_melee").duplicate()
	data.scales_with_room_multiplier = true
	actor.configure(data, "enemy", null, Vector2.ZERO)
	room.add_child(actor)
	_check(actor.max_hp == 25, "ordinary multiplier 14*1.5 then fixed +4")
	actor.free()
	var gs: Node = root.get_node("GameState")
	gs.set("collectibles", {"C032": 1})
	var collectible: Script = load("res://scene/items/collectible_catalog.gd") as Script
	var factor: float = float(collectible.call("elite_health_multiplier"))
	_check(factor > 1.0, "C032 fixture actually activates elite health multiplier")
	actor = _actor("rhodes_melee_elite")
	_check(actor.max_hp == roundi(18.0 * factor) + 4, "elite rounded then C032 rounded then fixed +4")
	actor.free()
	gs.set("collectibles", {})
	room.set_meta(&"boss_hp_multiplier", 2.0)
	var boss_catalog: Script = load("res://resources/config/chapter5_boss_catalog.gd") as Script
	var packed: PackedScene = load(EnemyPaths.scene_path("enemy_exusiai")) as PackedScene
	var boss: Variant = packed.instantiate()
	boss.config = boss_catalog.call("boss_config", "enemy_exusiai")
	room.add_child(boss)
	_check(boss.max_hp == boss.config.max_hp * 2 + 4, "boss room multiplier before fixed +4")
	boss.free()
	await _new_room(false)
	actor = _actor("rhodes_melee")
	_check(actor.max_hp == 14, "fresh fourth floor after boosted rooms has no persistent bonus")
	actor.free()

## 六种Boss使用正式编队工厂，两种堡垒使用真实资源与脚本。
func _test_bosses_and_fortresses() -> void:
	var boss_catalog: Script = load("res://resources/config/chapter5_boss_catalog.gd") as Script
	var snapshots: Dictionary = {}
	for boost: bool in [false, true]:
		await _new_room(boost)
		for id: String in boss_catalog.call("template_ids"):
			var unit: Variant = load("res://scene/chapter5/chapter5_boss_unit.gd").new()
			unit.setup(id, "enemy", 205)
			unit.position = Vector2(350, 250)
			unit.goal_position = unit.position
			room.add_child(unit)
			unit.set_physics_process(false)
			var boss: Variant = unit.get("boss")
			if boost:
				_assert_boost(boss, snapshots[id] as Array, id)
			else:
				snapshots[id] = _stats(boss)
			unit.free()
		for kind: String in ["steel", "sandstone"]:
			var fortress: Variant = field.call("fortress", room, "F0", kind, Vector2(600, 400))
			fortress.set_physics_process(false)
			if boost:
				_assert_boost(fortress, snapshots[kind] as Array, "fortress_" + kind)
				_check(fortress.config.max_hp == int((snapshots[kind] as Array)[0]), kind + " fortress resource unchanged")
			else:
				snapshots[kind] = _stats(fortress)
			fortress.free()

## 已保存第五层场景验证父节点_enter_tree先于子节点_ready，且开局驻军与友军分流。
func _test_saved_room() -> void:
	if is_instance_valid(room):
		room.queue_free()
		await process_frame
	room = (load("res://scene/chapter5/chapter5_normal_1.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	_check(int(room.get_meta(&"enemy_hp_bonus", 0)) == 4, "saved room installs hp metadata while entering tree")
	_check(is_equal_approx(float(room.get_meta(&"enemy_defense_bonus", 0.0)), 0.5), "saved room installs defense metadata")
	_check(is_equal_approx(float(room.get_meta(&"enemy_magic_resistance_bonus", 0.0)), 0.5), "saved room installs resistance metadata")
	var fortress_count: int = 0
	for child: Node in room.get_children():
		if child.get_script() == load("res://resources/enemies/common/chapter5_fortress.gd"):
			var fortress: Variant = child
			fortress_count += 1
			_check(fortress.max_hp == fortress.config.max_hp + 4, "saved fortress receives hp before its ready")
			_check(is_equal_approx(fortress.get_defense(), fortress.config.defense + 0.5), "saved fortress receives defense before its ready")
	_check(fortress_count > 0, "saved room includes real fortresses")
	var battle: Node = room.get_node("WaveSpawner")
	battle.set("opening_hostile_delay", 0.0) ## 开场等待由 test_chapter5_battle 专项覆盖。
	battle.set("opening_support_delay", 0.0)
	battle.call("_begin_floor5")
	## 第五层没有开场支援：直接请求一轮友门援军并落地，核对我方不吃敌方加成。
	battle.call("_queue_support_round", battle.call("_support_fallback_point") as Vector2, true)
	battle.call("_flush_support_queue")
	var garrisons: int = 0
	var supports: int = 0
	for unit: Variant in battle.get("units"):
		for actor: Variant in unit.members:
			actor.set_physics_process(false)
			if str(unit.team) == "enemy":
				garrisons += 1
				var scaled_hp: int = roundi(float(actor.config.max_hp) * (actor.config.elite_hp_multiplier if actor.is_elite else 1.0))
				_check(actor.max_hp == scaled_hp + 4, "saved garrison " + actor.name + " exact hp once")
				_check(is_equal_approx(actor.get_defense(), actor.config.defense + 0.5), "saved garrison " + actor.name + " defense")
			else:
				supports += 1
				_check(actor.max_hp == actor.config.max_hp, "saved support " + actor.name + " hp excluded")
				_check(is_equal_approx(actor.get_defense(), actor.config.defense), "saved support " + actor.name + " defense excluded")
	_check(garrisons > 0 and supports > 0, "saved scene actually initializes garrisons and support")
	var wreck: Node2D = load("res://scene/world/destructible_wreck.gd").new() as Node2D
	wreck.position = Vector2(500, 400)
	wreck.call("setup", "car", 24.0, Vector2(32, 32), null)
	room.add_child(wreck)
	_check(is_equal_approx(float(wreck.get("current_hp")), 24.0), "neutral wreck keeps hp24")
	wreck.call("receive_wreck_damage", 2.0, &"spell", "enemy")
	_check(is_equal_approx(float(wreck.get("current_hp")), 22.0), "neutral wreck no environment resistance")

## 顺序执行各组对照并清理音频与房间。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	field = load("res://_tools/data/chapter5_tool_field.gd") as Script
	catalog = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	await _test_actors()
	await _test_scaling_order()
	await _test_bosses_and_fortresses()
	await _test_saved_room()
	room.queue_free()
	await process_frame
	var audio: Node = root.get_node("AudioManager")
	audio.call("stop_bgm")
	for child: Node in audio.get_children():
		if child is AudioStreamPlayer:
			child.stop()
			child.stream = null
	await create_timer(0.2).timeout
	print("FLOOR_ENEMY_BALANCE checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)