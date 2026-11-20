## ===== 已有效果负面：部署快照、近战条件与碎骨节奏 =====
extends "res://_tools/tests/support/test_harness.gd"

var arena: Node2D ## 独立测试房间。
var gs: Node ## 真实成长容器。
var w: Variant ## W部署入口。
var ks: Variant ## 弑君者近战入口。
var skull: Variant ## 碎骨充能与射击入口。

## 等待自动加载就绪。
func _initialize() -> void:
	_run.call_deferred()

## 实例化真实角色，关闭物理以隔离计时。
func _actor(role: String) -> Variant:
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	if role != "w":
		actor.set_script(load("res://scene/actors/skull_actor.gd" if role == "skull" else "res://scene/actors/squad_actor.gd"))
		actor.role_id = role
	arena.add_child(actor)
	actor.set_physics_process(false)
	actor.collision_layer = 0
	return actor

## 正式授予接口验证每个完整等级参数。
func _grant(role: String, series: String, level: int) -> void:
	for step: int in range(int(gs.call("get_effect_level", role, series)) + 1, level + 1):
		_check(bool(gs.call("grant_effect", series + "_" + str(step))), "授予 " + series + str(step))

## 生成远离角色且无掉落的真实零防敌人。
func _enemy() -> Variant:
	var enemy: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	enemy.position = Vector2(1000.0, 1000.0)
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.defense = 0
	enemy.config.magic_resistance = 0.0
	enemy.config.pickup_drop_chance = 0.0
	enemy.current_hp = 1000.0
	enemy.max_hp = 1000
	return enemy

## 固定暴击结果读取实际直接伤害，不推进流血计时。
func _hit(enemy: Variant, crit: bool = false) -> float:
	var before: float = enemy.current_hp
	ks.next_attack_crit_bonus = 10.0 if crit else -10.0
	ks._attack_enemy(enemy)
	return before - float(enemy.current_hp)

## 通过真实部署入口读取快照；调用方负责立即释放盒子。
func _box(nested: bool = false) -> Variant:
	w._spawn_clown_box(arena, Vector2(700.0, 700.0), false, nested)
	return arena.get_child(arena.get_child_count() - 1)

## 仅检查采纳条目的负面，不改玩家存档或已有效果。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	w = _actor("w")
	ks = _actor("kingslayer")
	skull = _actor("skull")
	_grant("w", "w_surprise", 1)
	var normal: Variant = _box()
	var base_fuse: float = normal.fuse
	var base_box_damage: float = normal.damage
	normal.free()
	_grant("w", "w_nested_box", 1)
	normal = _box()
	var nested: Variant = _box(true)
	_check(is_equal_approx(normal.fuse, base_fuse), "套娃不延迟手放盒子")
	_check(is_equal_approx(nested.fuse, base_fuse + 1.0), "套娃生成盒子引信增加1秒")
	normal.free()
	nested.free()
	_grant("w", "w_nested_box", 3)
	var before: int = arena.get_child_count()
	for attempt: int in range(1000):
		w.spawn_nested_boxes(Vector2(700.0, 700.0))
		if arena.get_child_count() > before:
			break
	_check(arena.get_child_count() > before, "真实套娃生成入口触发")
	for index: int in range(arena.get_child_count() - 1, before - 1, -1):
		nested = arena.get_child(index)
		_check(is_equal_approx(float(nested.fuse), base_fuse + 1.0), "真实套娃生成延迟快照")
		nested.free()
	_grant("w", "w_shock", 1)
	normal = _box()
	_check(is_equal_approx(normal.damage, base_box_damage), "震荡I不降低盒子伤害")
	normal.free()
	for level: int in [2, 3]:
		_grant("w", "w_shock", level)
		normal = _box()
		_check(is_equal_approx(normal.damage, base_box_damage - 0.5), "震荡等级" + str(level) + "只扣一次0.5盒伤")
		normal.free()
	gs.call("reset_run")
	ks.melee_damage = 4.0
	var base_attack: float = ks.get_attack_damage()
	for level: int in [1, 2]:
		_grant("kingslayer", "ks_assassin", level)
		ks.status.clear()
		_check(is_equal_approx(ks.get_attack_damage(), base_attack - 0.5), "暗杀非隐匿攻击降低0.5等级" + str(level))
		ks.status.apply_stealth(5.0)
		_check(is_equal_approx(ks.get_attack_damage(), base_attack), "暗杀隐匿恢复基础攻击等级" + str(level))
		var enemy: Variant = _enemy()
		_check(is_equal_approx(_hit(enemy), base_attack + 1.0), "暗杀隐匿实伤仍有攻击加成等级" + str(level))
		enemy.free()
	gs.call("reset_run")
	ks.status.clear()
	_grant("kingslayer", "ks_laceration", 1)
	var target: Variant = _enemy()
	_check(is_equal_approx(_hit(target), base_attack), "裂伤I首刀不扣伤害")
	target.free()
	_grant("kingslayer", "ks_laceration", 2)
	target = _enemy()
	_check(is_equal_approx(_hit(target), base_attack - 0.5), "裂伤II首刀降低0.5")
	_check(target.has_bleed(), "降低直接伤害仍铺流血")
	_check(is_equal_approx(_hit(target), base_attack + 0.5), "裂伤II流血目标仍增伤0.5")
	target.free()
	target = _enemy()
	var crit_scale: float = (load("res://scene/combat/combat_rules.gd") as Script).crit_damage("kingslayer", 0.0)
	_check(is_equal_approx(_hit(target, true), (base_attack - 0.5) * crit_scale), "裂伤代价在暴击倍率之前扣除")
	target.free()
	_grant("kingslayer", "ks_laceration", 3)
	target = _enemy()
	_check(is_equal_approx(_hit(target), base_attack - 0.5), "裂伤III继承首刀代价")
	target.free()
	gs.call("reset_run")
	var base_recharge: float = skull._grenade_recharge_interval()
	_grant("skull", "sk_heavy_shell", 1)
	_check(is_equal_approx(skull._grenade_recharge_interval(), base_recharge + 0.5), "重炮榴弹充能增加0.5秒")
	skull.form_buff_time_left = 5.0
	_check(is_equal_approx(skull._grenade_recharge_interval(), 3.0), "重炮强化状态充能也增加0.5秒")
	skull.form_buff_time_left = 0.0
	skull.is_elevated = false
	var ground_interval: float = skull._get_effective_fire_interval()
	skull.is_elevated = true
	var elevated_interval: float = skull._get_effective_fire_interval()
	_grant("skull", "sk_vantage", 1)
	_check(is_equal_approx(skull._get_effective_fire_interval(), elevated_interval / 0.85), "优势枪位高台总射速降低15%")
	skull.is_elevated = false
	_check(is_equal_approx(skull._get_effective_fire_interval(), ground_interval), "优势枪位不降低地面射速")
	await create_timer(1.0).timeout
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	current_scene = null
	arena.queue_free()
	await process_frame
	await process_frame
	print("EFFECT_DOWNSIDES_TEST checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
