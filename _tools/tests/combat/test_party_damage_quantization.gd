## ===== 我方伤害半点向下取整：原始敌人配置与最终受伤分开验证 =====
extends "res://_tools/tests/support/test_harness.gd"

var arena: Node2D ## 独立测试场地。
var gs: Node ## 不触碰档案的本局状态。

## 自动加载就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 创建真实队员或基础Player以覆盖两条受伤入口。
func _actor(path: String, role: String) -> Variant:
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	if not path.is_empty():
		actor.set_script(load(path))
		actor.role_id = role
	arena.add_child(actor)
	actor.set_physics_process(false)
	actor.position = Vector2(-1000, -1000)
	return actor

## 不受上一刀无敌帧或血盾干扰。
func _hit(actor: Variant, amount: float, kind: StringName = &"spell") -> float:
	actor.is_invincible = false
	actor.invincible_time_left = 0.0
	actor.shield_cells = 0.0
	actor.current_hp = 20.0
	actor.take_damage(amount, kind)
	return 20.0 - float(actor.current_hp)

## 核对基础、危机、减伤后及护盾扣除前的实际量化。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("crisis_level", 2)
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	_check(is_equal_approx(CombatRules.floor_party_damage(2.2), 2.0), "2.2向下取2")
	_check(is_equal_approx(CombatRules.floor_party_damage(2.9), 2.5), "2.9向下取2.5")
	_check(is_equal_approx(CombatRules.floor_party_damage(2.5), 2.5), "精确半点保持")
	_check(is_zero_approx(CombatRules.floor_party_damage(0.49)), "不足半点归零")
	_check(is_equal_approx(CrisisLevel.enemy_damage(2.2), 2.0), "我方危机倍率1也向下取整")
	gs.set("crisis_level", 5)
	_check(is_equal_approx(CrisisLevel.enemy_damage(2.0), 2.0), "我方危机倍率1.2取2而非2.5")
	gs.set("crisis_level", 2)
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	var base: Resource = catalog.actor_config("rhodes_melee")
	var elite: Resource = catalog.actor_config("rhodes_melee_elite")
	_check(is_equal_approx(float(elite.get("attack_damage")), ceilf(float(base.get("attack_damage")) * 1.2 * 2.0) / 2.0), "敌人原始精英伤害处理独立且未改动")
	var actors: Array[Variant] = [_actor("", "w"), _actor("res://scene/actors/squad_actor.gd", "w"), _actor("res://scene/actors/squad_actor.gd", "kingslayer"), _actor("res://scene/actors/skull_actor.gd", "skullshatterer")]
	for actor: Variant in actors:
		_check(is_equal_approx(_hit(actor, 2.2), 2.0), "真实受击最终2.2取2 " + actor.effect_role())
		_check(is_equal_approx(_hit(actor, 2.9), 2.5), "真实受击最终2.9取2.5 " + actor.effect_role())
		_check(is_zero_approx(_hit(actor, 0.49)), "正数法伤不足半点不扣血 " + actor.effect_role())
		gs.set("collectibles", {"C042": 1})
		_check(is_equal_approx(_hit(actor, 3.2), 3.5), "法伤增幅后3.52再取3.5 " + actor.effect_role())
		gs.set("collectibles", {})
		actor.is_invincible = false
		actor.shield_cells = 5.0
		actor.take_damage(2.2, &"spell")
		_check(is_equal_approx(actor.shield_cells, 3.0), "护盾前取半点 " + actor.effect_role())
	print("PARTY_QUANTIZATION checks=%d failures=%d" % [checks, failures])
	arena.queue_free()
	for child: Node in root.get_node("AudioManager").get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	quit(1 if failures else 0)
