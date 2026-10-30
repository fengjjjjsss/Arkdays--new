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
	_check(kinds.size() == 24, "全部24种现有弹体/变体入池")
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
		elif kind in ["grenade", "spell_grenade", "sky_grenade"] or shot.has_meta(&"w_arc"):
			shot.call("_detonate")
		else:
			shot.call("_on_body_entered", source)
			_check(not shot.is_queued_for_deletion(), kind + "忽略我方")
			shot.call("_on_body_entered", enemy)
		_check(enemy.current_hp < 100.0, kind + "实际伤敌")
		_check(enemy.last_damage_source != null and enemy.last_damage_source.get_ref() == source, kind + "归因W")
		_check(is_equal_approx(source.current_hp, hp), kind + "无友伤")
		shot.free()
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
