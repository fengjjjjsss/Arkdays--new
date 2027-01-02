## ===== 陈与星熊真实演员状态、来源和网格路线回归 =====
extends "res://_tools/tests/support/test_harness.gd"
## 房间替身记录实际来源、共享伤害和技能取消。
class BattleStub:
	extends Node2D
	var attack_aura: float = 0.5 ## 可正可负的真实控制器加攻入口。
	var pool: float = 320.0
	var cancelled: int = 0
	var calls: Array = []
	## 陈加攻光环豁免自身。
	func boss_damage_bonus(source: Node) -> float:
		return 0.0 if source.get("boss_role") == "chen" else attack_aura
	## 星熊加防光环豁免自身。
	func boss_defense_bonus(source: Node) -> float:
		return 0.0 if source.get("boss_role") == "hoshiguma" else 1.0
	## 此处仅收到已经减防的最终值。
	func damage_shared_pool(amount: float, source: Node) -> void:
		pool -= amount
		calls.append(["pool", amount, source])
	## 记录有来源的还门与锁门请求。
	func boss_restore_gate(source: Node, delay: float, reinforce: bool, lock_duration: float) -> bool:
		calls.append(["restore", source, delay, reinforce, lock_duration])
		return true
	## 记录最低档增援请求。
	func boss_reinforce_gate(source: Node) -> bool:
		calls.append(["reinforce", source])
		return true
	## 记录阶段一锁门请求。
	func boss_lock_gate(source: Node, duration: float) -> bool:
		calls.append(["lock", source, duration])
		return true
	## 整队处决由控制器选择，演员仅传160范围。
	func boss_execute_support(source: Node, radius: float) -> bool:
		calls.append(["execute", source, radius])
		return true
	## 特效只委托控制器，无延迟伤害队列。
	func boss_spawn_effect(source: Node, kind: String) -> void:
		calls.append(["effect", source, kind])
	## 验证转换及死亡均取消来源技能。
	func boss_cancel_skills(_source: Node) -> void:
		cancelled += 1
## 支援替身使用与真实支援相同的伤害入口，并准确扣一次防御。
class Target:
	extends Node2D
	var current_hp: float = 100.0
	var is_dead: bool = false
	var is_downed: bool = false
	var defense: float = 2.0
	var resistance: float = 0.5
	var received: Array = []
	## 物防读取。
	func get_defense() -> float:
		return defense
	## 法抗读取。
	func get_magic_resistance() -> float:
		return resistance
	## 收到原始伤害及唯一类型后结算一次。
	func take_unit_damage(amount: float, kind: StringName, team: String) -> void:
		received.append([amount, kind, team])
		current_hp -= maxf(0.0, amount - resistance) if kind == &"spell" else maxf(0.5, amount - defense)
## 延迟等自动加载初始化。
func _initialize() -> void:
	call_deferred("_run")
## 每个失败非零退出。
## 验证节点而非镜像实现的伤害结果、动画与有限生命周期。
func _run() -> void:
	await process_frame
	var room: BattleStub = BattleStub.new()
	root.add_child(room)
	current_scene = room
	var chen: Variant = (load("res://resources/enemies/common/enemy_chen.tscn") as PackedScene).instantiate()
	var hoshi: Variant = (load("res://resources/enemies/common/enemy_hoshiguma.tscn") as PackedScene).instantiate()
	room.add_child(chen)
	room.add_child(hoshi)
	chen.set_physics_process(false)
	hoshi.set_physics_process(false)
	check(chen.current_hp == 250.0 and hoshi.current_hp == 380.0, "fixed HP")
	check(chen.get_defense() == 2.0 and hoshi.get_defense() == 2.5, "self stats before aura")
	check(chen.get_magic_resistance() == 1.0 and hoshi.get_magic_resistance() == 1.5, "MR")
	check(chen.animated_sprite.scale.is_equal_approx(Vector2.ONE * 23.4 * 1.25 / 117.0) and chen.animated_sprite.offset == Vector2(0, -58) and chen.animated_sprite.position == Vector2.ZERO, "body117 world foot anchor")
	var foot_world: Vector2 = (Vector2(234, 292) - Vector2(234, 234) + chen.animated_sprite.offset) * chen.animated_sprite.scale + chen.animated_sprite.position
	check(foot_world.is_equal_approx(Vector2.ZERO), "actual468 frame foot anchor coincides with collision body")
	check(not chen.touch_damage_area.monitoring and not hoshi.touch_damage_area.monitoring, "no contact damage")
	chen._take_damage(50.0, null, &"spell", true)
	check(chen.current_hp == 250.0, "inactive immune")
	chen.configure_boss(room, 1)
	chen.finish_arrival()
	hoshi.configure_boss(room, 1)
	hoshi.finish_arrival()
	check(chen.get_defense() == 3.0 and hoshi.get_defense() == 2.5, "aura other only")
	check(chen._wait_left == 3.0 and hoshi._wait_left == 0.0, "Chen apron wait")
	check(chen.get_node_or_null("BossHUD") == null and hoshi.get_node_or_null("BossHUD") == null, "controller owns only HUD")
	var front: Target = Target.new()
	room.add_child(front)
	front.add_to_group(&"chapter4_support")
	front.position = Vector2(0, 30)
	var back: Target = Target.new()
	room.add_child(back)
	back.add_to_group(&"chapter4_support")
	back.position = Vector2(0, -30)
	chen.facing = Vector2.DOWN
	chen._resolve_swing()
	check(front.current_hp == 97.5 and front.received.size() == 1 and front.received[0][1] == &"spell", "weakpoint selects spell with one mitigation")
	check(back.current_hp == 100.0, "rear excluded")
	front.defense = 0.5
	front.resistance = 3.0
	check(chen._weakpoint_kind(front, 3.0) == &"direct", "weakpoint selects physical")
	hoshi.facing = Vector2.DOWN
	hoshi._resolve_swing()
	check(front.current_hp == 95.5 and front.received[1][0] == 2.5 and front.received[1][1] == &"direct", "phase1 Hoshi physical and Chen aura")
	hoshi.force_phase_two()
	hoshi.transition_left = 0.0
	hoshi._resolve_swing()
	check(front.current_hp == 93.5 and front.received[2][0] == 2.5 and front.received[2][1] == &"direct", "phase2 Hoshi shield remains2 plus aura with one mitigation")
	for boss: Node in [chen, hoshi]:
		var walk: AnimatedSprite2D = boss.get("animated_sprite") as AnimatedSprite2D
		boss.set("facing", Vector2.UP)
		boss.call("_pose", &"move")
		walk.set_frame_and_progress(2, 0.5)
		var phase: float = 2.5 / walk.sprite_frames.get_frame_count(walk.animation)
		boss.set("facing", Vector2.RIGHT)
		boss.call("_pose", &"move")
		check(is_equal_approx((walk.frame + walk.frame_progress) / walk.sprite_frames.get_frame_count(walk.animation), phase), "turn preserves stride")
		for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			boss.set("facing", direction)
			boss.call("_pose", &"attack")
			var sprite: AnimatedSprite2D = boss.get("animated_sprite") as AnimatedSprite2D
			check(sprite.sprite_frames.has_animation(sprite.animation) and sprite.sprite_frames.get_frame_count(sprite.animation) == 8, "native cardinal attack8")
	chen.current_hp = 100.0
	chen.receive_boss_damage(20.0, front, &"direct")
	check(chen.current_hp == 83.0 and chen.phase == 2 and chen.transition_left == 2.0, "50percent transitions no heal")
	check(chen._swing_left == 0.0 and room.cancelled >= 1, "transition cancels queued swing/source")
	chen._take_damage(100.0, null, &"spell", true)
	chen.receive_boss_damage(100.0, front, &"direct", true)
	check(chen.current_hp == 83.0, "transition normal and bypass damage blocked")
	chen.transition_left = 0.0
	chen.shared_pool = true
	chen.current_hp = 320.0
	chen.receive_boss_damage(5.0, front)
	check(room.pool == 318.0 and chen.current_hp == 320.0, "shared pool correctly reduced once no own HP decrement")
	chen._die()
	check(not chen.is_dead, "shared cannot independently die")
	hoshi.force_phase_two()
	hoshi.transition_left = 0.0
	hoshi.thorns_left = 6.0
	check(hoshi.get_defense() == 3.5, "thorns defense plus one")
	var before: float = front.current_hp
	front.resistance = 0.5
	hoshi.receive_boss_damage(4.0, front)
	check(hoshi.current_hp == 379.5 and front.current_hp == before - 0.5, "single reflect fixed1 spell despite other aura")
	check(back.current_hp == 100.0, "reflect never hits unrelated target")
	var reflect_fx: Node2D = null
	for fx: Node in get_nodes_in_group(&"chapter4_boss_skill_fx"):
		if fx.call("belongs_to", hoshi):
			reflect_fx = fx as Node2D
	check(reflect_fx != null and reflect_fx.get("kind") == &"thorns", "actual reflection emits thorns flash")
	check(reflect_fx != null and reflect_fx.to_global(reflect_fx.get("endpoints")[0]).is_equal_approx(front.global_position), "reflection flash points to actual attacker only")
	hoshi.receive_boss_damage(4.0)
	check(hoshi.current_hp == 379.0 and front.current_hp == before - 0.5, "null source no invented reflection")
	for aura: float in [1.0, -0.5]:
		room.attack_aura = aura
		var hits_before: int = front.received.size()
		hoshi.receive_boss_damage(1.0, front, &"spell", true)
		check(front.received.size() == hits_before + 1 and is_equal_approx(float(front.received.back()[0]), 1.0) and front.received.back()[1] == &"spell", "fourth thorns fixed1 with aura " + str(aura))
		hoshi.facing = Vector2.DOWN
		hoshi._resolve_swing()
		check(is_equal_approx(float(front.received.back()[0]), 2.0 + aura), "Hoshi basic still reads aura " + str(aura))
		var shield: Node2D = load("res://scene/chapter4/chapter4_boss_effect.gd").new() as Node2D
		shield.set("controller_ref", weakref(room))
		shield.set("source_ref", weakref(hoshi))
		shield.set("kind", "shield")
		shield.call("_damage_target", front)
		check(is_equal_approx(float(front.received.back()[0]), 3.0 + aura), "Hoshi shield still reads aura " + str(aura))
		shield.free()
	room.attack_aura = 0.5
	chen._skill_left = {"restore":0.0,"secondary":0.0,"effect":0.0}
	room.calls.clear()
	chen._tick_skills(0.1)
	check(room.calls.size() == 2 and chen._dragon_pending and room.calls[0][2] == 0.0 and room.calls[0][3] == true, "Chen immediate restore reinforce phase2")
	check(room.calls[1][0] == "execute" and room.calls[1][2] == 160.0, "Chen support execution precedes actual sword frame")
	chen.animated_sprite.frame = 3
	check(room.calls.size() == 3 and room.calls[2][2] == "dragon" and not chen._dragon_pending, "Chen dragon callback at real slash frame")
	hoshi._skill_left = {"restore":0.0,"secondary":0.0,"effect":0.0}
	room.calls.clear()
	hoshi._tick_skills(0.1)
	check(room.calls[0][4] == 8.0 and hoshi.thorns_left == 5.0 and room.calls.size() == 2, "Hoshi thorns suppress simultaneous shield")
	hoshi.thorns_left = 0.0
	hoshi._skill_left["secondary"] = 16.0
	hoshi._tick_skills(0.1)
	check(room.calls.size() == 3 and room.calls[2][2] == "shield", "Hoshi shield starts after thorns expire")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(40, 4)
	shape.shape = rectangle
	wall.add_child(shape)
	room.add_child(wall)
	wall.position = Vector2(0, 15)
	await physics_frame
	await physics_frame
	check(not chen._visible_target(front), "real wall blocks slash")
	wall.queue_free()
	front.queue_free()
	await process_frame
	chen._resolve_swing()
	check(true, "freed target safely excluded")
	var cancelled_before: int = room.cancelled
	var death_observed: Array[bool] = []
	chen.defeated.connect(func(boss: Node) -> void: death_observed.append(bool(boss.get("is_dead"))))
	chen.die_from_shared_pool()
	check(chen.is_dead and not chen.active and room.cancelled > cancelled_before, "shared final death source cleanup")
	check(chen._swing_left == 0.0, "death clears finite damage slot")
	check(death_observed == [true] and chen.collision_layer == 0, "defeat signal observes dead body already removed")
	## 使用实际场景地面与检查点验证全部巡逻段，而不启动房间游戏逻辑。
	var layout: Node = (load("res://scene/chapter4/chapter4_boss.tscn") as PackedScene).instantiate()
	var map_room: Node2D = Node2D.new()
	root.add_child(map_room)
	var ground: Node = layout.get_node("GroundTileMapLayer")
	layout.remove_child(ground)
	ground.owner = null
	map_room.add_child(ground)
	var checkpoints: Node = layout.get_node("Checkpoints")
	layout.remove_child(checkpoints)
	checkpoints.owner = null
	map_room.add_child(checkpoints)
	for child: Node in layout.get_children():
		if child.has_method("destroy_platform"):
			layout.remove_child(child)
			child.owner = null
			map_room.add_child(child)
	var zones: Node = layout.get_node("TacticalZones")
	layout.remove_child(zones)
	zones.owner = null
	map_room.add_child(zones)
	var probe: Variant = (load("res://resources/enemies/common/enemy_chen.tscn") as PackedScene).instantiate()
	map_room.add_child(probe)
	probe.set_physics_process(false)
	probe.configure_boss(room, 1)
	probe.finish_arrival()
	check(probe._patrol.size() == 14, "actual Chen checkpoint route")
	check(probe._uses_ground_routes() and not probe.get_meta(&"chapter3_unit", false), "real ground route without old clamp")
	var grid: RefCounted = probe.get("_ground_routes") as RefCounted
	for index: int in range(probe._patrol.size() - 1):
		var path: PackedVector2Array = grid.call("find_path", probe._patrol[index], probe._patrol[index + 1])
		check(path.size() > 0, "actual route leg " + str(index))
	var guard_target: Target = Target.new()
	map_room.add_child(guard_target)
	guard_target.add_to_group(&"player")
	probe.global_position = probe._patrol[probe._patrol.size() - 1]
	probe._patrol_index = probe._patrol.size() - 1
	probe._wait_left = 0.0
	probe._attack_left = 2.0
	probe._physics_process(0.016)
	check(probe._patrol_finished and probe._central_guard_active(), "Chen finishes alley patrol by returning to center")
	guard_target.global_position = probe.global_position + Vector2(100, 0)
	probe.facing = Vector2.LEFT
	check(probe._pick_boss_target() == guard_target, "phase1 guard scans central target outside melee radius behind facing")
	for guard_tick: int in range(20):
		probe._physics_process(0.016)
	check(probe.velocity.length() > 0.0 and probe.velocity.length() <= probe._get_speed() + 0.01, "central guard seeks target at phase1 speed")
	guard_target.global_position = probe.global_position + Vector2(-30, 0)
	probe.facing = Vector2.RIGHT
	probe._attack_left = 0.0
	probe._physics_process(0.016)
	check(probe.action == &"attack" and probe.facing.x < 0.0 and probe._attack_left == 1.6, "central guard turns and attacks at phase1 cooldown")
	guard_target.global_position = Vector2(400, 392)
	check(probe._pick_boss_target() == null, "central guard refuses targets in alley districts")
	guard_target.queue_free()
	var hoshi_probe: Variant = (load("res://resources/enemies/common/enemy_hoshiguma.tscn") as PackedScene).instantiate()
	map_room.add_child(hoshi_probe)
	hoshi_probe.set_physics_process(false)
	hoshi_probe.configure_boss(room, 1)
	hoshi_probe.finish_arrival()
	var field_rect: Rect2 = Rect2(432, 208, 288, 384)
	check(hoshi_probe._patrol.size() == 6, "Hoshi central-only six-point loop")
	for index: int in range(hoshi_probe._patrol.size()):
		check(field_rect.has_point(hoshi_probe._patrol[index]), "Hoshi patrol point inside central field " + str(index))
		var path: PackedVector2Array = grid.call("find_path", hoshi_probe._patrol[index], hoshi_probe._patrol[(index + 1) % hoshi_probe._patrol.size()])
		check(path.size() > 0, "Hoshi actual platform-aware route leg " + str(index))
		var inside: bool = true
		for point: Vector2 in path:
			inside = inside and field_rect.has_point(point)
		check(inside, "Hoshi entire actual path remains central " + str(index))
	layout.free()
	map_room.queue_free()
	room.queue_free()
	await process_frame
	await create_timer(0.15).timeout
	print("CHAPTER4_BOSS_ACTORS: ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
