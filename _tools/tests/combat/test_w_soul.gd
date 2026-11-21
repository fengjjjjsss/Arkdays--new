## ===== W魂灵：每次独立爆炸附加真伤与来源隔离回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var arena: Node2D ## 独立场地，不读取玩家存档。
var actor: Variant ## 真实W角色。
var gs: Node ## 正式成长容器。

## 自动加载完成后开始。
func _initialize() -> void:
	_run.call_deferred()

## 高双防目标让附加真伤与普通保底伤害明确分开。
func _enemy() -> Variant:
	var enemy: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	enemy.position = Vector2(500.0, 500.0)
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.defense = 10
	enemy.config.magic_resistance = 10.0
	enemy.config.pickup_drop_chance = 0.0
	enemy.add_defense_break(1)
	enemy.current_hp = 1000.0
	enemy.max_hp = 1000
	return enemy

## 真实爆炸实体在目标附近结算，再清理目标以隔离各组。
func _blast(path: String, method: String, expected: float, label: String, props: Dictionary = {}) -> void:
	var enemy: Variant = _enemy()
	var blast: Variant = (load(path) as Script).new()
	for key: String in props:
		blast.set(key, props[key])
	if path.ends_with("w_random_shell.gd"):
		blast.w_source = weakref(actor)
		blast.landing = enemy.position
	elif path.ends_with("operator_big_fireball.gd") or path.ends_with("collectible_effect.gd") or path.ends_with("collectible_standard.gd"):
		blast.source_ref = weakref(actor)
	else:
		blast.source = actor
	blast.position = enemy.position
	arena.add_child(blast)
	blast.set_physics_process(false)
	if path.ends_with("collectible_standard.gd"):
		blast._armed = true
		blast.call(method, actor)
	else:
		blast.call(method)
	_check(is_equal_approx(1000.0 - float(enemy.current_hp), expected), label)
	enemy.free()
	if is_instance_valid(blast) and not blast.is_queued_for_deletion():
		blast.queue_free()

## 遍历正式爆炸入口并检查成长等级、重复爆炸与非W来源。
func _run() -> void:
	gs = root.get_node("GameState")
	gs.call("reset_run")
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	actor = (load("res://scene/player.tscn") as PackedScene).instantiate()
	arena.add_child(actor)
	actor.set_physics_process(false)
	actor.position = Vector2.ZERO
	var effects: Script = load("res://scene/combat/w_box_effects.gd") as Script
	var enemy: Variant = _enemy()
	effects.soul_hit(enemy, actor)
	_check(enemy.current_hp == 1000.0, "未获得魂灵不附伤")
	_check(gs.call("grant_effect", "w_soul_1"), "授予魂灵I")
	enemy.status.clear()
	effects.soul_hit(enemy, actor)
	_check(enemy.current_hp == 1000.0, "未破防目标不触发魂灵")
	enemy.add_defense_break(1)
	effects.soul_hit(enemy, actor)
	_check(enemy.current_hp == 999.0, "魂灵I无视高物防与法抗")
	effects.soul_hit(enemy, actor)
	_check(enemy.current_hp == 998.0, "独立第二次爆炸再次附伤")
	_check(gs.call("grant_effect", "w_soul_2"), "授予魂灵II")
	effects.soul_hit(enemy, actor)
	_check(enemy.current_hp == 996.0, "魂灵II附加2点真伤")
	effects.soul_hit(enemy, null)
	_check(enemy.current_hp == 996.0, "无来源不附伤")
	enemy.free()
	_blast("res://scene/effects/w_time_bomb.gd", "_detonate", 3.5, "同次盒子三段只附加一次魂灵", {"hits":3})
	_blast("res://scene/effects/w_time_bomb.gd", "_detonate", 2.0, "法术盒子伤害被抗完仍附真伤", {"arts_level":1})
	_blast("res://scene/effects/skull_grenade.gd", "_apply_explosion", 2.5, "W妙妙枪榴弹附伤")
	_blast("res://scene/effects/sneak_blast.gd", "_apply", 2.5, "奇袭爆炸附伤")
	_blast("res://scene/combat/w_random_shell.gd", "_detonate", 2.5, "妙妙枪曲射爆炸附伤")
	_blast("res://scene/chapter5/operator_big_fireball.gd", "explode", 2.0, "火山灰爆炸附伤", {"target_team":&"enemy", "burn_seconds":0.0})
	_blast("res://scene/items/collectible_effect.gd", "detonate", 2.5, "藏品二次爆炸附伤", {"kind":"mine"})
	_blast("res://scene/items/collectible_standard.gd", "strike", 2.5, "W触发战旗冲击附伤")
	var other: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	other.set_script(load("res://scene/actors/squad_actor.gd"))
	other.role_id = "kingslayer"
	arena.add_child(other)
	other.set_physics_process(false)
	enemy = _enemy()
	effects.soul_hit(enemy, other)
	_check(enemy.current_hp == 1000.0, "其他角色不使用W魂灵")
	enemy.current_hp = 1.0
	effects.soul_hit(enemy, actor)
	_check(enemy.is_dead and enemy.kill_credit() == actor and enemy.last_damage_kind == &"explosion", "附伤击杀归因W爆炸")
	_check((load("res://scene/items/collectible_combat.gd") as Script).party_role(actor) == "w", "附伤抑制状态正确恢复")
	await create_timer(1.0).timeout
	arena.queue_free()
	## 清理爆炸音频播放句柄，避免无声headless退出时音频线程仍持有流。
	for child: Node in root.get_node("AudioManager").get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	## 播放停止异步提交给音频线程；保留真实时间让其释放WAV播放句柄。
	await create_timer(0.15, true, false, true).timeout
	await process_frame
	print("W_SOUL_TEST checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
