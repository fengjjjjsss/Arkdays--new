## ===== 实挥帧、伤害槽与四向剑气回归；可选实际GPU八帧图 =====
extends "res://_tools/tests/support/test_harness.gd"
## 支援替身只记录真实结算次数。
class Target:
	extends Node2D
	var current_hp: float = 100.0
	var hits: int = 0
	var facing: Vector2 = Vector2.RIGHT
	## 原始伤害唯一入口。
	func take_unit_damage(_amount: float, _kind: StringName, _team: String) -> void:
		hits += 1
## 延后树初始化。
func _initialize() -> void:
	_run.call_deferred()
## 非零失败退出。
## 实际演员与真实剑气，逐向检查关键帧及不中途结算。
func _run() -> void:
	await process_frame
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var target: Target = Target.new()
	room.add_child(target)
	target.add_to_group(&"chapter4_support")
	for role: String in ["chen", "hoshiguma"]:
		var boss: Variant = load("res://resources/enemies/common/enemy_" + role + ".tscn").instantiate()
		room.add_child(boss)
		boss.set_physics_process(false)
		boss.configure_boss(room, 1)
		boss.finish_arrival()
		boss._skill_left = {"restore": 999.0, "secondary": 999.0, "effect": 999.0}
		check(boss.animated_sprite.scale.is_equal_approx(Vector2.ONE * 29.25 / 117.0), role + " 25percent body scale")
		for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			boss.facing = direction
			boss._begin_swing()
			boss.animated_sprite.pause()
			var key: int = 2 if role == "hoshiguma" and direction.x != 0.0 else 3
			boss.animated_sprite.frame = key - 1
			check(boss._swing_fx == null, role + " no slash during windup " + str(direction))
			boss.animated_sprite.frame = key
			check(is_instance_valid(boss._swing_fx) and boss._swing_fx.get("_elapsed") > 0.0, role + " slash visible exactly on active frame " + str(direction))
			var first_fx: Node2D = boss._swing_fx
			boss.animated_sprite.frame = key + 1
			boss.animated_sprite.frame = key
			check(boss._swing_fx == first_fx, role + " active frame revisiting cannot duplicate slash")
			check(is_equal_approx(boss._swing_left, 0.8), role + " damage slot unchanged")
			target.position = direction * 30.0
			var before: int = target.hits
			boss._physics_process(0.79)
			check(target.hits == before, role + " visual did not deal early damage")
			boss._physics_process(0.02)
			check(target.hits == before + 1 and boss.action == &"idle", role + " original end damage once")
			boss._cancel_swing()
			boss._begin_swing()
			boss.animated_sprite.pause()
			boss.animated_sprite.frame = key
			var effect: Node2D = boss._swing_fx
			boss.status.apply_stun(1.0)
			boss._physics_process(0.01)
			check(effect.is_queued_for_deletion() and boss._swing_left == 0.0, role + " stun cancels slash and damage")
			boss.status.update(2.0)
			await process_frame
		for rate: float in [1.5, 0.5]:
			boss._pose(&"move")
			boss.facing = Vector2.RIGHT
			boss.apply_effect_speed(&"timing_probe", 1.0, rate, 10.0)
			boss._begin_swing()
			check(is_equal_approx(boss.animated_sprite.speed_scale, rate), role + " attack animation reads " + str(rate) + " rate")
			var key: int = 2 if role == "hoshiguma" else 3
			## 播放真实AnimatedSprite，不手动跳帧，观察加速/减速后的刀光帧。
			await create_timer(float(key) / (10.0 * rate) + 0.04).timeout
			check(is_instance_valid(boss._swing_fx) and boss.animated_sprite.frame >= key and boss.animated_sprite.frame <= key + 1, role + " real playback active frame at scaled time " + str(rate))
			boss.animated_sprite.pause()
			target.position = Vector2(30,0)
			var before: int = target.hits
			boss._physics_process(0.79 / rate)
			check(target.hits == before and boss.action == &"attack", role + " scaled damage still waits full clip " + str(rate))
			boss._physics_process(0.02 / rate)
			check(target.hits == before + 1 and boss.action == &"idle", role + " scaled full clip resolves once " + str(rate))
			check(is_equal_approx(boss.animated_sprite.speed_scale, 1.0), role + " movement resets animation speed")
			boss._effect_speeds.clear()
			boss._cancel_swing()
			await process_frame
		boss._pose(&"move")
		boss._begin_swing()
		boss.animated_sprite.pause()
		boss._physics_process(0.10)
		boss.apply_effect_speed(&"timing_probe", 1.0, 0.5, 10.0)
		boss._physics_process(0.10)
		check(is_equal_approx(boss.animated_sprite.speed_scale, 0.5) and is_equal_approx(boss._swing_left, 0.65), role + " mid-swing rate uses same elapsed animation and damage rate")
		boss._cancel_swing()
		boss._pose(&"move")
		check(is_equal_approx(boss.animated_sprite.speed_scale, 1.0), role + " interrupted move restores native rate")
		boss.queue_free()
		await process_frame
	var source: Node2D = Node2D.new()
	room.add_child(source)
	source.position = Vector2(576.3, 400.7)
	var dragon: Node2D = load("res://scene/chapter4/chapter4_boss_effect.gd").new()
	room.add_child(dragon)
	dragon.call("setup", room, source, "dragon")
	dragon.set_physics_process(false)
	var directions: Dictionary = {}
	for index: int in range(1600):
		var before: Vector2 = dragon.global_position
		dragon.call("_move_effect", 0.05 if index % 3 else 0.001)
		var offset: Vector2 = dragon.global_position - before
		check(absf(offset.x) < 0.00001 or absf(offset.y) < 0.00001, "cardinal even near off-grid corners " + str(index))
		check(offset.length() <= 100.0 * (0.05 if index % 3 else 0.001) + 0.0001, "speed capped even at corners " + str(index))
		check((dragon.get("_roam_bounds") as Rect2).grow(-20.99).has_point(dragon.global_position), "sword head stays in room bounds " + str(index))
		if offset.length_squared() > 0.0000001:
			directions[offset.normalized().round()] = true
	check(directions.size() == 4, "all four orthogonal directions traversed")
	check(dragon.get("hit_radius") == 16.0 and dragon.get("lifetime") == 10.0, "larger visual preserves contact and lifetime")
	room.queue_free()
	await process_frame
	await create_timer(0.15).timeout
	print("CHAPTER4_BOSS_VISUAL_TIMING: ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
## 八帧实挥图同时覆盖两Boss四向，叠加真实分段剑气。
