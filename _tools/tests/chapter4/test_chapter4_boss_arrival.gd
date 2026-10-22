## ===== Boss真实入场、二阶段首轮技能与高台过滤回归 =====
extends "res://_tools/tests/support/test_harness.gd"
## 实际技能来源与种类记录，不替代演员技能状态机。
class BattleStub:
	extends Node2D
	var effects: Array[String] = []
	## 效果调用捕获。
	func boss_spawn_effect(_source: Node, kind: String) -> void:
		effects.append(kind)
## 高台与地面目标共用存活契约。
class Target:
	extends Node2D
	var current_hp: float = 100.0
	var on_platform: bool = false
	var is_elevated: bool = false
	## 记录实际挥砍伤害。
	func take_unit_damage(amount: float, _kind: StringName, _team: String) -> void:
		current_hp -= amount
## 等待自动加载初始化。
func _initialize() -> void:
	call_deferred("_run")
## 真实节点结果断言。
## 动画入场期间不移动碰撞脚点、不受伤、不施法。
func _run() -> void:
	await process_frame
	var room: BattleStub = BattleStub.new()
	root.add_child(room)
	current_scene = room
	var chen: Variant = (load("res://resources/enemies/common/enemy_chen.tscn") as PackedScene).instantiate()
	var hoshi: Variant = (load("res://resources/enemies/common/enemy_hoshiguma.tscn") as PackedScene).instantiate()
	room.add_child(chen)
	room.add_child(hoshi)
	chen.position = Vector2(400, 300)
	hoshi.position = Vector2(480, 300)
	for boss: Variant in [chen, hoshi]:
		boss.set_physics_process(false)
		boss.configure_boss(room, 2, true)
		var anchor: Vector2 = boss.global_position
		var health: float = boss.current_hp
		check(boss.phase == 2 and boss.arrival_active and boss.is_centurion_invulnerable(), "final shared pair starts phase2 invulnerable")
		check(boss.animated_sprite.modulate.a == 0.0 and boss.animated_sprite.position.y == -112.0, "invisible at elevated sprite point")
		boss._physics_process(0.225)
		check(is_equal_approx(boss.animated_sprite.modulate.a, 0.5) and boss.animated_sprite.position.y == -112.0, "fade first without descent")
		boss.receive_boss_damage(1000.0, null, &"spell", true)
		check(boss.current_hp == health and room.effects.is_empty(), "arrival bypass hits ignored and no cast")
		boss._physics_process(0.5)
		check(boss.animated_sprite.modulate.a == 1.0 and boss.animated_sprite.position.y < 0.0 and boss.animated_sprite.position.y > -112.0, "fully visible accelerating descent")
		check(boss.global_position == anchor and boss.velocity == Vector2.ZERO, "collision foot never moves during drop")
		for index: int in range(4):
			boss._arrival_elapsed = 1.0 + float(index) * 0.09 + 0.01
			boss._step_arrival(0.0)
			check(boss.animated_sprite.animation == &"down" and boss.animated_sprite.frame == [0, 1, 1, 0][index], "down crouch forward/reverse frame " + str(index))
		boss._step_arrival(0.1)
		check(not boss.arrival_active and not boss.is_centurion_invulnerable(), "finite crouch finishes invulnerability")
		check(boss.animated_sprite.position == Vector2.ZERO and boss.animated_sprite.modulate.a == 1.0, "foot sprite restored after landing")
	check(float(chen._skill_left.effect) == 2.0 and float(hoshi._skill_left.effect) == 2.5, "phase2 early effect slots untouched by arrival")
	chen._skill_left = {"restore": 50.0, "secondary": 50.0, "effect": 0.0}
	chen._tick_skills(0.016)
	check(chen._dragon_pending and chen.action == &"attack", "no ground target still starts sword emission")
	chen.animated_sprite.frame = 3
	check(room.effects.has("dragon") and not chen._dragon_pending, "dragon spawned at native swing frame")
	chen._cancel_swing()
	chen.animated_sprite.frame = 7
	chen._skill_left.effect = 0.0
	chen._tick_skills(0.016)
	check(chen.animated_sprite.frame == 0, "same animation restarts frame zero rather than reusing old frame7")
	chen.animated_sprite.frame = 3
	check(room.effects.count("dragon") == 2, "repeated same-direction sword emits exactly once")
	chen._cancel_swing()
	chen._skill_left.effect = 0.0
	chen._tick_skills(0.016)
	chen._cancel_swing()
	check(float(chen._skill_left.effect) <= 1.0, "pre-swing interruption does not consume full 24second sword cooldown")
	hoshi._skill_left = {"restore": 50.0, "secondary": 8.0, "effect": 2.5}
	hoshi._tick_skills(2.6)
	check(room.effects.has("shield") and hoshi.thorns_left == 0.0, "phase2 first shield not suppressed by first thorns")
	var elevated: Target = Target.new()
	room.add_child(elevated)
	elevated.add_to_group(&"player")
	elevated.position = chen.position + Vector2(0, 10)
	elevated.on_platform = true
	var ground: Target = Target.new()
	room.add_child(ground)
	ground.add_to_group(&"player")
	ground.position = chen.position + Vector2(0, 20)
	check(chen._pick_boss_target() == ground, "nearest elevated player excluded")
	check(hoshi._pick_boss_target() == ground, "Hoshi also ignores elevated player")
	ground.on_platform = true
	check(chen._pick_boss_target() == null, "only high platform candidates yields no lock")
	ground.on_platform = false
	ground.is_elevated = true
	check(chen._pick_boss_target() == null, "playable SkullActor is_elevated also excluded")
	ground.is_elevated = false
	ground.set_meta(&"on_platform", true)
	check(chen._pick_boss_target() == null, "platform metadata also excluded")
	chen._cancel_swing()
	chen.facing = Vector2.DOWN
	chen._resolve_swing()
	check(elevated.current_hp == 100.0 and ground.current_hp == 100.0, "ground swing cannot damage elevated bodies")
	hoshi.position = chen.position + Vector2(240, 0)
	check(chen._needs_separation() and hoshi._needs_separation(), "far pair pauses new attack")
	var goal: Vector2 = chen._separation_goal(chen.position - Vector2(20, 0))
	check(goal.x > chen.position.x and goal.distance_to(hoshi.position) == 112.0, "far pair returns reachable approach goal")
	hoshi.position = chen.position + Vector2(80, 0)
	check(not chen._needs_separation() and chen._separation_goal(chen.position) == chen.position, "distance within four to eight tiles preserves movement")
	hoshi.position = chen.position + Vector2(40, 0)
	check(chen._needs_separation() and chen._separation_goal(chen.position).x < chen.position.x, "minimum existing gap retained")
	room.queue_free()
	await process_frame
	await create_timer(0.2).timeout
	print("C4_BOSS_ARRIVAL checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
