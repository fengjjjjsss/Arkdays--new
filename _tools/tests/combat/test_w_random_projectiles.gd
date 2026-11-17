## ===== 妙妙枪真实弹体池回归：全类型构造、独立随机、友方安全与伤害归因 =====
extends "res://_tools/tests/support/test_harness.gd"

## 延迟到autoload就绪后加载角色相关脚本。
func _initialize() -> void:
	call_deferred("_run")

## 每种弹体都入树并触发真实命中，检查敌伤与友方安全。
func _run() -> void:
	var audio: Node = root.get_node("AudioManager")
	var audio_pool: Array = (audio.get("_sfx_pool") as Array).duplicate()
	(audio.get("_sfx_pool") as Array).clear()
	var factory: Script = load("res://scene/combat/w_random_projectiles.gd")
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	var source: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	room.add_child(source)
	source.set_physics_process(false)
	var enemy: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	enemy.position = Vector2(200, 0)
	room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.defense = 0.0
	var hp: float = source.current_hp
	var kinds: Array[String] = factory.call("kinds")
	_check(kinds.size() == 26, "全部26种现有弹体/变体入池")
	for kind: String in kinds:
		var shot: Node2D = factory.call("create", kind, source, Vector2.RIGHT, 1.0) as Node2D
		_check(shot != null and str(shot.get_meta(&"w_random_kind")) == kind, "构造真实弹体 " + kind)
		if shot == null:
			continue
		if shot.has_meta(&"w_arc"):
			shot.set("landing", enemy.position)
		room.add_child(shot)
		shot.set_physics_process(false)
		shot.global_position = enemy.global_position
		enemy.current_hp = 100.0
		if kind == "bullet":
			shot.call("hit_enemy", enemy)
		elif kind in ["dragon", "shield"]:
			_check(not shot.call("_eligible", source), kind + "忽略我方")
			_check(shot.call("_eligible", enemy), kind + "索敌")
			shot.call("_damage_target", enemy)
		elif kind in ["grenade", "spell_grenade", "sky_grenade"] or shot.has_meta(&"w_arc"):
			shot.call("_detonate")
		else:
			shot.call("_on_body_entered", source)
			_check(not shot.is_queued_for_deletion(), kind + "忽略我方")
			shot.call("_on_body_entered", enemy)
		var expected: float = 1.5 if kind in ["ranged", "reunion_spell", "boss_round"] else 5.0 if kind in ["grenade", "spell_grenade", "sky_grenade"] else 4.0 if kind == "dragon" else 3.0 if kind == "shield" else 0.0
		if expected > 0.0:
			_check(is_equal_approx(100.0 - enemy.current_hp, expected), kind + "原基础伤害叠加W的攻击加成")
		_check(enemy.current_hp < 100.0, kind + "实际伤敌")
		_check(enemy.last_damage_source != null and enemy.last_damage_source.get_ref() == source, kind + "归因W")
		_check(is_equal_approx(source.current_hp, hp), kind + "无友伤")
		shot.free()
	gs.call("grant_effect", "w_attack_1")
	gs.call("grant_effect", "w_wacky_gun_1")
	var attack_bonus: float = float(gs.call("get_damage_bonus", "w"))
	gs.get("collectibles")["C009"] = 1
	_check(is_equal_approx(float(gs.call("get_damage_bonus", "w")), attack_bonus + 0.5), "妙妙枪发射者的攻击叠加佣兵磨刀石")
	seed(34)
	var roll: Node2D = factory.call("fire", source, Vector2.UP, 0.0)
	var roll_kind: String = str(roll.get_meta(&"w_random_kind"))
	var damage_property: String = "hit_damage" if roll_kind in ["dragon", "shield"] else "damage"
	var raw_damage: float = float(roll.get(damage_property))
	roll.free()
	seed(34)
	_check(source._spawn_bullet(Vector2.UP), "W通过自己的射击入口发射妙妙枪")
	var boosted: Node2D = room.get_child(-1) as Node2D
	_check(boosted.get_meta(&"w_random_kind") == roll_kind and is_equal_approx(float(boosted.get(damage_property)), raw_damage + attack_bonus + 0.5), "正式妙妙枪弹体同时叠加W的攻击效果和藏品")
	boosted.free()
	var seen: Dictionary = {}
	var repeats: bool = false
	var previous: String = ""
	seed(20261030)
	for index: int in range(500):
		var shot: Node2D = factory.call("fire", source, Vector2.RIGHT, 1.0) as Node2D
		_check(shot != null, "随机发射成功")
		if shot == null:
			continue
		var kind: String = str(shot.get_meta(&"w_random_kind"))
		seen[kind] = true
		repeats = repeats or kind == previous
		previous = kind
		_check(not shot.is_in_group(&"enemy_bullet") and not shot.is_in_group(&"boss_bullet"), "友方弹不进危险组")
		shot.free()
	_check(seen.size() == kinds.size(), "固定种子500次覆盖全部类型")
	_check(repeats, "允许连续同种，不是轮转或洗牌")
	_check(factory.call("create", "unknown", source, Vector2.RIGHT, 1.0) == null, "非法类型安全拒绝")
	_check(factory.call("fire", source, Vector2.ZERO, 1.0) == null, "零方向安全拒绝")
	room.queue_free()
	await process_frame
	(audio.get("_sfx_pool") as Array).assign(audio_pool)
	for node: Node in audio.get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	await create_timer(0.2).timeout
	print("W_RANDOM_PROJECTILES checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
