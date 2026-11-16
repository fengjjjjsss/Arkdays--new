## ===== 第五层六首领全房光环：真实编队、房间隔离与结算入口回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var room: Node2D = null
var auras: Script = null
var bosses: Dictionary = {}
var units: Dictionary = {}
const NAMES: Array[String] = ["chen", "hoshiguma", "exusiai", "texas", "eyjafjalla", "angelina"]

## 原始命中探针不引入无敌或护甲，便于识别重复加值。
class HitProbe extends Node2D:
	var is_dead: bool = false
	var is_downed: bool = false
	var current_hp: float = 10000.0
	var on_platform: bool = false
	var hits: Array[Dictionary] = []
	## 支援统一受击接口。
	func take_unit_damage(amount: float, kind: StringName, _team: String) -> void:
		hits.append({"amount":amount, "kind":kind})
	## 普通伤害入口。
	func take_damage(amount: float, kind: StringName = &"direct") -> void:
		hits.append({"amount":amount, "kind":kind})
	## 刀光可比较物理与法术弱点。
	func get_defense() -> float:
		return 0.0
	## 刀光可比较物理与法术弱点。
	func get_magic_resistance() -> float:
		return 0.0
	## 剑雨保留眩晕调用。
	func apply_stun(_seconds: float) -> void:
		pass

## autoload完成后再加载战斗类。
func _initialize() -> void:
	_run.call_deferred()

## 累计断言并保留失败名称。
## 精确比较光环固定数值。
func _equal(value: float, expected: float, label: String) -> void:
	_check(is_equal_approx(value, expected), "%s got=%s expected=%s" % [label, value, expected])

## 真实已保存Chapter5Room负责_enter_tree登记，测试从不手动补光环meta。
func _new_room() -> Node2D:
	var result: Node2D = (load("res://scene/chapter5/chapter5_normal_1.tscn") as PackedScene).instantiate() as Node2D
	result.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(result)
	return result

## 真实BossUnit工厂负责来源注册；冻结行动避免测试过程中自主战斗。
func _spawn(name: String, destination: Node2D) -> Node2D:
	var unit: Node2D = (load("res://scene/chapter5/chapter5_boss_unit.gd") as Script).new() as Node2D
	unit.call("setup", "c5_boss_" + name + "_group", "enemy", 42)
	unit.position = Vector2(450, 300)
	unit.set("goal_position", unit.position)
	destination.add_child(unit)
	unit.process_mode = Node.PROCESS_MODE_DISABLED
	var boss: Node2D = unit.get("boss") as Node2D
	if name in ["chen", "hoshiguma"]:
		boss.call("finish_arrival")
	return unit

## 从真实编队护卫选出常规敌人。
func _guard() -> Node2D:
	var members: Array = units["chen"].get("members")
	return members[1] as Node2D

## 六种同时生效时，各项都只取一份；不同类型可以同时存在。
func _all(subject: Node, label: String) -> void:
	_equal(float(auras.call("damage_bonus", subject, &"direct")), 0.5, label + " direct")
	_equal(float(auras.call("damage_bonus", subject, &"spell")), 1.0, label + " spell")
	_equal(float(auras.call("defense_bonus", subject)), 1.0, label + " defense")
	_equal(float(auras.call("resistance_bonus", subject)), 0.5, label + " resistance")
	_equal(float(auras.call("attack_rate_scale", subject)), 1.2, label + " attack rate")
	_equal(float(auras.call("move_speed_scale", subject)), 1.2, label + " movement")
	_equal(float(auras.call("spawn_interval_scale", subject)), 0.75, label + " spawn interval")
	_equal(float(auras.call("population_scale", subject)), 1.25, label + " population")

## 非敌方、不同房间、无来源房间不接受任何属性加值。
func _none(subject: Node, label: String) -> void:
	_equal(float(auras.call("damage_bonus", subject, &"direct")), 0.0, label + " direct")
	_equal(float(auras.call("damage_bonus", subject, &"spell")), 0.0, label + " spell")
	_equal(float(auras.call("defense_bonus", subject)), 0.0, label + " defense")
	_equal(float(auras.call("resistance_bonus", subject)), 0.0, label + " resistance")
	_equal(float(auras.call("attack_rate_scale", subject)), 1.0, label + " attack rate")
	_equal(float(auras.call("move_speed_scale", subject)), 1.0, label + " movement")

## 六来源真实注册、不同集团共享、自身例外及非敌方排除。
func _test_sources() -> void:
	_check(bool(room.get_meta(&"chapter5_boss_aura_room", false)), "real Chapter5Room registers aura room")
	for name: String in NAMES:
		var unit: Node2D = _spawn(name, room)
		units[name] = unit
		bosses[name] = unit.get("boss")
		var boss: Node = bosses[name] as Node
		_check(boss.is_in_group(&"chapter5_aura_source"), name + " registered by real BossUnit")
		_check(str(boss.get_meta(&"chapter5_boss_id", "")) == "enemy_" + name, name + " source identity")
	_all(_guard(), "escort")
	var fortress: Node2D = (load("res://_tools/data/chapter5_tool_field.gd") as Script).call("fortress", room, "AuraFortress", "steel", Vector2(240, 240)) as Node2D
	_all(fortress, "real fortress")
	fortress.free()
	_equal(float(auras.call("damage_bonus", bosses["chen"], &"direct")), 0.0, "Chen excludes own attack aura")
	_equal(float(auras.call("damage_bonus", bosses["chen"], &"spell")), 0.5, "Chen still receives Eyja spell aura")
	_equal(float(auras.call("defense_bonus", bosses["hoshiguma"])), 0.0, "Hoshiguma excludes own defense aura")
	_equal(float(auras.call("attack_rate_scale", bosses["exusiai"])), 1.2, "Exusiai includes self")
	var eyja: Node = bosses["eyjafjalla"] as Node
	var eyja_config: Resource = eyja.get("config") as Resource
	_equal(float(auras.call("resistance_bonus", eyja)), 0.0, "Eyja excludes own resistance aura")
	_equal(float(eyja.call("get_magic_resistance")), float(eyja_config.get("magic_resistance")) + 0.5, "Eyja receives only floor resistance bonus")
	_equal(float(eyja.call("boss_aura_damage", 2.5, &"spell")), 3.0, "Eyja spell damage receives Chen aura only")
	_equal(float(auras.call("attack_rate_scale", eyja)), 1.2, "Eyja still receives Exusiai aura")
	_equal(float(auras.call("move_speed_scale", bosses["angelina"])), 1.2, "Angelina includes self")
	for name: String in ["exusiai", "texas", "angelina"]:
		_all(bosses[name], name + " receives different source buffs")
	var duplicate: Node2D = _spawn("chen", room)
	_equal(float(auras.call("damage_bonus", _guard(), &"direct")), 0.5, "same-type Chen does not stack")
	duplicate.free()
	var support_unit: Node2D = (load("res://scene/chapter4/chapter4_unit.gd") as Script).new() as Node2D
	support_unit.call("setup", "c5_support_assault", "support", 7)
	room.add_child(support_unit)
	_none((support_unit.get("members") as Array)[0] as Node, "real support")
	var player: Node = room.get_node("Player")
	_none(player, "real player")
	var wreck: Node2D = Node2D.new()
	room.add_child(wreck)
	wreck.add_to_group(&"chapter5_wreck")
	_none(wreck, "wreck")
	wreck.free()
	support_unit.free()
	## 环境加值与光环加值相加；不修改配置资源。
	var guard: Node2D = _guard()
	var config: Resource = guard.get("config") as Resource
	_equal(float(guard.call("get_defense")), float(config.get("defense")) + 1.5, "real actor environment plus defense aura")
	_equal(float(guard.call("get_magic_resistance")), float(config.get("magic_resistance")) + 1.0, "real actor environment plus resistance aura")

## 同一树内另一真实房间不泄漏；离树即失效，重进树恢复。
func _test_room_isolation() -> void:
	var other: Node2D = _new_room()
	var other_unit: Node2D = _spawn("chen", other)
	var other_guard: Node = (other_unit.get("members") as Array)[1] as Node
	_equal(float(auras.call("defense_bonus", other_guard)), 0.0, "other real room does not see Hoshiguma")
	_equal(float(auras.call("attack_rate_scale", other_guard)), 1.0, "other real room does not see Exusiai")
	var source: Node = bosses["angelina"] as Node
	var owner_unit: Node = units["angelina"] as Node
	owner_unit.remove_child(source)
	_equal(float(auras.call("move_speed_scale", _guard())), 1.0, "source exit immediately removes movement aura")
	other_unit.add_child(source)
	_equal(float(auras.call("move_speed_scale", _guard())), 1.0, "source reparent to other room stays isolated")
	_equal(float(auras.call("move_speed_scale", other_guard)), 1.2, "reparented live source applies in destination room")
	other_unit.remove_child(source)
	owner_unit.add_child(source)
	_equal(float(auras.call("move_speed_scale", _guard())), 1.2, "live source reentry restores aura")
	other.free()

## 原始命中应始终只收到一轮陈/羊加值。
func _last(probe: HitProbe, expected: float, kind: StringName, label: String) -> void:
	_check(not probe.hits.is_empty(), label + " receives actual hit")
	if not probe.hits.is_empty():
		_equal(float(probe.hits.back()["amount"]), expected, label + " amount")
		_check(probe.hits.back()["kind"] == kind, label + " kind")
	probe.hits.clear()

## 命中入口执行真实物法弹、炮弹、激光、剑雨与荆棘；不预先把光环写入基础伤害。
func _test_damage() -> void:
	var probe: HitProbe = HitProbe.new()
	room.add_child(probe)
	probe.position = Vector2(500, 300)
	probe.add_to_group(&"chapter4_support")
	var shooter: Node2D = _guard()
	for kind: StringName in [&"direct", &"spell"]:
		var shot: Node2D = (load("res://scene/chapter4/chapter4_projectile.gd") as Script).new() as Node2D
		shot.set("damage", 2.0)
		shot.set("damage_kind", kind)
		shot.set("shooter_ref", weakref(shooter))
		shot.position = probe.position
		room.add_child(shot)
		shot.call("_on_body_entered", probe)
		_last(probe, 3.0 if kind == &"spell" else 2.5, kind, "real projectile " + str(kind))
		if is_instance_valid(shot):
			shot.free()
	var laser: Node2D = (load("res://scene/chapter3/chapter3_caster_laser.gd") as Script).new() as Node2D
	laser.set("source", shooter)
	laser.set("damage", 2.0)
	room.add_child(laser)
	laser.position = probe.position - Vector2(30, 0)
	laser.set("_endpoint", Vector2(100, 0))
	laser.call("_apply_hit")
	_last(probe, 3.0, &"spell", "real laser")
	laser.free()
	var texas: Node = bosses["texas"] as Node
	var field: Node = (load("res://scene/chapter5/operator_boss_field.gd") as Script).new()
	texas.add_child(field)
	field.set("kind", &"sword_rain")
	var victims: Array[Node2D] = [probe]
	field.call("_resolve_sword", probe.global_position, victims)
	_last(probe, 1.5, &"spell", "real sword rain")
	field.free()
	var hoshi: Node = bosses["hoshiguma"] as Node
	hoshi.set("thorns_left", 3.0)
	hoshi.call("receive_boss_damage", 1.0, probe, &"spell", true)
	_last(probe, 0.5, &"spell", "fifth thorns ignores both attack and spell aura")
	probe.free()

## 各Boss死亡只撤销自身那一类，其他来源保持；普通敌人和护卫仍活着。
func _test_independent_deaths() -> void:
	var guard: Node = _guard()
	for name: String in NAMES:
		var boss: Node = bosses[name] as Node
		boss.call("_die")
		_check(boss.get("is_dead") == true, name + " actual death")
		_equal(float(auras.call("damage_bonus", guard, &"direct")), 0.0, name + " Chen aura removed")
		_equal(float(auras.call("defense_bonus", guard)), 0.0 if name != "chen" else 1.0, name + " defense follows own source")
		_equal(float(auras.call("attack_rate_scale", guard)), 1.2 if name in ["chen", "hoshiguma"] else 1.0, name + " attack follows own source")
		_equal(float(auras.call("spawn_interval_scale", guard)), 0.75 if name in ["chen", "hoshiguma", "exusiai"] else 1.0, name + " spawn follows own source")
		_equal(float(auras.call("population_scale", guard)), 1.25 if name in ["chen", "hoshiguma", "exusiai"] else 1.0, name + " population follows own source")
		_equal(float(auras.call("resistance_bonus", guard)), 0.5 if name in ["chen", "hoshiguma", "exusiai", "texas"] else 0.0, name + " resistance follows own source")
		_equal(float(auras.call("move_speed_scale", guard)), 1.0 if name == "angelina" else 1.2, name + " movement follows own source")
	_check(guard.get("is_dead") == false, "source deaths leave regular escorts alive")
	_none(guard, "all sources dead")

## 不载入用户存档；测试后释放房间与所有来源。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	auras = load("res://scene/chapter5/chapter5_boss_auras.gd") as Script
	room = _new_room()
	current_scene = room
	_test_sources()
	_test_room_isolation()
	_test_damage()
	_test_independent_deaths()
	room.free()
	await process_frame
	print("CHAPTER5_AURAS checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
