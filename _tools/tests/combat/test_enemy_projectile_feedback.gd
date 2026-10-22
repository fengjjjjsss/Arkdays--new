## ===== 真实出膛间隔、死亡取消、弹丸碰撞和碎骨分阶段防御专项 =====
extends SceneTree
var _checks: int = 0
var _fails: int = 0
var _room: Node2D
var _boss: Node2D
var _seen: Dictionary = {}
var _last_origin: Vector2 = Vector2.ZERO
var _round_frames: Array[int] = []

## Autoload就绪后运行真实场景。
func _initialize() -> void:
	call_deferred("_run")

## 保存实际断言结果。
func _check(value: bool, message: String) -> void:
	_checks += 1
	if not value:
		_fails += 1
		push_error("PROJECTILE_FAIL " + message)

## 捕获实际生成子弹，出生元数据必须与身体原点一致。
func _collect() -> void:
	if is_instance_valid(_boss):
		_last_origin = _boss.global_position
	for child: Node in _room.get_children():
		if child is Area2D and child.has_meta("spawn_origin") and not _seen.has(child.get_instance_id()):
			_seen[child.get_instance_id()] = true
			_check((child.get_meta("spawn_origin") as Vector2).is_equal_approx(_last_origin), "每颗子弹出生于当前庞贝身体中心")
			var frame: int = int(child.get_meta("spawn_physics_frame"))
			if not _round_frames.has(frame):
				_round_frames.append(frame)

## 真实物理帧提供时钟；冻结敌人导航后只推进其原生连发函数。
func _run() -> void:
	await process_frame
	_room = Node2D.new()
	root.add_child(_room)
	current_scene = _room
	var player: Node2D = load("res://scene/player.tscn").instantiate() as Node2D
	player.position = Vector2(420, 180)
	_room.add_child(player)
	player.set_physics_process(false)
	player.set("dev_invincible", true)
	_boss = load("res://resources/enemies/common/enemy_boss.tscn").instantiate() as Node2D
	_boss.position = Vector2(180, 180)
	_room.add_child(_boss)
	_boss.set_physics_process(false)
	await physics_frame
	await physics_frame
	_boss.call("_fire_triple_burst")
	_collect()
	_check(bool(_boss.call("_target_action_locked")), "连发期间保持锁定目标")
	_check(_seen.size() == 3, "首帧仅三束首发，未瞬间预铺十二发")
	for index: int in range(45):
		await physics_frame
		_boss.position += Vector2(0.5, 0)
		_boss.call("_update_bullet_chain", 1.0 / float(Engine.physics_ticks_per_second))
		_collect()
	_check(_seen.size() == 12, "实际完成三束四轮共十二发")
	_check(_round_frames.size() == 4, "四轮处于四个不同物理帧")
	for index: int in range(1, _round_frames.size()):
		var gap: float = float(_round_frames[index] - _round_frames[index - 1]) / float(Engine.physics_ticks_per_second)
		_check(gap >= 0.2 and gap <= 0.24, "连发实际间隔约0.212秒")
	_boss.call("_fire_triple_burst")
	_collect()
	_check(_seen.size() == 15, "第二次起手只追加首轮三发")
	_boss.call("_die")
	_check(int(_boss.get("_burst_shots_left")) == 0, "实际死亡函数清空待发轮次")
	for index: int in range(25):
		await physics_frame
		if is_instance_valid(_boss):
			_boss.call("_update_bullet_chain", 1.0 / float(Engine.physics_ticks_per_second))
		_collect()
	_check(_seen.size() == 15, "死亡后未发出的九颗弹被取消")
	var caster: Node2D = load("res://resources/enemies/reunion/enemy_reunion_caster.tscn").instantiate() as Node2D
	caster.position = Vector2(100, 100)
	_room.add_child(caster)
	caster.set_physics_process(false)
	caster.call("_fire_spell")
	var caster_bullets: int = 0
	for child: Node in caster.get_children():
		if child is Area2D and child.has_method("configure_pixel_visual"):
			caster_bullets += 1
			_check(is_equal_approx((child.get_node("CollisionShape2D").shape as CircleShape2D).radius, 4.0) and not bool(child.get("short_tail")), "术士放大白芯弹碰撞4px，无枪弹尾巴")
	_check(caster_bullets == 3, "真实术士保留三发法术")
	var skull: Node2D = load("res://resources/enemies/sarkaz/enemy_skullshatterer.tscn").instantiate() as Node2D
	skull.position = Vector2(100, 220)
	_room.add_child(skull)
	skull.set_physics_process(false)
	for phase: int in range(3):
		skull.set("_boss_phase", phase)
		_check(int(skull.call("get_defense")) == (0 if phase == 0 else 1), "碎骨阶段防御正确")
	skull.set("_boss_phase", 0)
	skull.call("_fire_fan", Vector2(300, 220))
	for child: Node in skull.get_children():
		if child is Area2D and child.has_method("configure_pixel_visual"):
			_check(bool(child.get("short_tail")) and is_equal_approx(float(child.get("hit_radius")), 4.0), "碎骨枪弹4px白芯及极短尾巴")
	_room.queue_free()
	await process_frame
	for node: Node in root.get_children():
		if node.name == "AudioManager":
			for audio: Node in node.get_children():
				if audio is AudioStreamPlayer:
					audio.stop()
					audio.stream = null
	await create_timer(0.3).timeout
	print("ENEMY_PROJECTILE_FEEDBACK checks=%d fails=%d" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
