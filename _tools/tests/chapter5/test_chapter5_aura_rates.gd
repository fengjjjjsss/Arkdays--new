## ===== 第五层真实Boss、堡垒与有限武器的动态攻击速率回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var room: Node2D = null
var source: Enemy = null
var target: Enemy = null
var operator: Enemy = null
var fortress: Enemy = null
var weapon: Node = null
var friendly_weapon: Node = null

## 等待autoload初始化后装配真实生产演员。
func _initialize() -> void:
	_run.call_deferred()

## 逐项累计失败，保留完整时钟隔离证据。
## 检查名义秒与真实推进量的关系。
func _near(value: float, expected: float, label: String) -> void:
	_check(absf(value - expected) < 0.0001, label + " got=" + str(value))

## 关闭整棵演员分支的自主推进，后续直接驱动生产物理函数。
func _freeze(node: Node) -> void:
	node.set_physics_process(false)
	node.set_process(false)
	for child: Node in node.get_children():
		_freeze(child)

## 真实第四/五层演员，使用生产武器子节点及独立配置。
func _actor(id: String, faction: String, point: Vector2) -> Enemy:
	var actor: Enemy = load("res://resources/enemies/common/chapter4_actor.gd").new() as Enemy
	var data: Chapter4ActorConfig = load("res://resources/config/chapter5_unit_catalog.gd").call("actor_config", id).duplicate() as Chapter4ActorConfig
	actor.call("configure", data, faction, null, Vector2.ZERO)
	actor.position = point
	room.add_child(actor)
	_freeze(actor)
	return actor

## 同一批实例在能天使存活和真实死亡后分别检查，不缓存光环倍率。
func _rates(expected: float) -> void:
	operator.set("skill_phase", &"wait")
	operator.set("skill_left", 100.0)
	operator.set("_attack_left", 10.0)
	operator.call("_physics_process", 0.1)
	_near(float(operator.get("_attack_left")), 10.0 - 0.1 * expected, "operator normal period")
	_near(float(operator.get("skill_left")), 99.9, "operator first wait stays real time")
	operator.call("_begin_swing")
	operator.call("_step_swing", 0.1)
	_near(float(operator.get("_swing_elapsed")), 0.1 * expected, "operator melee action")
	operator.set("_swing_elapsed", -1.0)
	operator.set("skill_phase", &"active")
	operator.set("skill_elapsed", 0.0)
	operator.set("_skill_attack_elapsed", 0.0)
	operator.call("_tick_skill_clock", 0.1)
	_near(float(operator.get("skill_elapsed")), 0.1, "operator active lifetime stays real")
	_near(float(operator.get("_skill_attack_elapsed")), 0.1 * expected, "operator skill emission clock")
	operator.set("skill_phase", &"cooldown")
	operator.set("skill_left", 10.0)
	operator.call("_tick_skill_clock", 0.1)
	_near(float(operator.get("skill_left")), 9.9, "operator cooldown stays real")
	fortress.set("active", true)
	fortress.set("_burst_left", 0)
	fortress.set("_round_left", 10.0)
	fortress.set("_door_left", 1.0)
	fortress.call("_physics_process", 0.1)
	_near(float(fortress.get("_round_left")), 10.0 - 0.1 * expected, "fortress round spacing")
	_near(float(fortress.get("_door_left")), 0.9, "fortress reinforcement door stays real")
	fortress.set("_burst_left", 2)
	fortress.set("_shot_left", 10.0)
	fortress.call("_physics_process", 0.1)
	_near(float(fortress.get("_shot_left")), 10.0 - 0.1 * expected, "fortress burst spacing")
	weapon.set("_shell_cd", 10.0)
	_check(bool(weapon.call("begin", target)), "weapon starts real animation")
	_near((weapon.get("_sprite") as AnimatedSprite2D).speed_scale, expected, "weapon animation speed")
	weapon.set("_waiting", false)
	weapon.set("_started", true)
	weapon.set("_events", [{"at":100.0,"first":false}])
	weapon.call("_physics_process", 0.1)
	_near(float(weapon.get("_elapsed")), 0.1 * expected, "weapon point-fire event clock")
	_near(float(weapon.get("_shell_cd")), 10.0 - 0.1 * expected, "weapon cannon reload")
	weapon.call("cancel")
	weapon.set("kind", "fuse")
	weapon.set("_target", weakref(target))
	weapon.set("_waiting", true)
	weapon.set("_fallback_left", 1.0)
	weapon.call("_physics_process", 0.1)
	_near(float(weapon.get("_fallback_left")), 0.9, "self-destruct fuse stays real")
	weapon.call("cancel")
	friendly_weapon.set("_shell_cd", 10.0)
	friendly_weapon.call("_physics_process", 0.1)
	_near(float(friendly_weapon.get("_shell_cd")), 9.9, "friendly reload excluded")

## 建立真实Boss来源并执行活到死的动态速率与时间隔离检查。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	var field: Script = load("res://_tools/data/chapter5_tool_field.gd") as Script
	room = field.call("build", self) as Node2D
	room.set_meta(&"chapter5_boss_aura_room", true)
	var unit: Node2D = load("res://scene/chapter5/chapter5_boss_unit.gd").new() as Node2D
	unit.call("setup", "c5_boss_exusiai_group", "enemy", 77)
	unit.position = Vector2(600, 300)
	unit.set("goal_position", unit.position)
	room.add_child(unit)
	_freeze(unit)
	source = unit.get("boss") as Enemy
	_check(source.is_in_group(&"chapter5_aura_source"), "real BossUnit registers source")
	operator = (load(EnemyPaths.scene_path("enemy_texas")) as PackedScene).instantiate() as Enemy
	operator.config = operator.config.duplicate() as EnemyConfig
	operator.config.move_speed = 0.0
	operator.position = Vector2(100, 100)
	room.add_child(operator)
	_freeze(operator)
	target = _actor("support_placeholder", "support", Vector2(180, 100))
	fortress = field.call("fortress", room, "F0", "steel", Vector2(400, 160)) as Enemy
	_freeze(fortress)
	var shooter: Enemy = _actor("armored_car", "enemy", Vector2(100, 160))
	weapon = shooter.get("weapon") as Node
	var friendly: Enemy = _actor("armored_car", "support", Vector2(160, 220))
	friendly_weapon = friendly.get("weapon") as Node
	_rates(1.2)
	source.call("_take_damage", 999999.0, null, &"direct")
	_check(source.is_dead, "real source death takes effect immediately")
	_rates(1.0)
	room.queue_free()
	for index: int in range(4):
		await process_frame
	print("CHAPTER5_AURA_RATES_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
