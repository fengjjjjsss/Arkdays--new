## ===== 战斗模式干员个人技能回归：共用原战斗测试的场景与手动时钟 =====
extends "res://_tools/tests/combat/test_operator_boss_combat.gd"

## 只切换本局模式，核对剧情资源没有被写回。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	root.get_node("GameState").set("run_mode", "battle")
	room = Node2D.new()
	root.add_child(room)
	current_scene = room
	await _obstacles()
	_clear_room()
	_exu()
	_clear_room()
	_texas()
	_clear_room()
	_eyja()
	_clear_room()
	_ange()
	_clear_room()
	_full_cycles()
	print("OPERATOR_BATTLE checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 验证换弹停火、易伤、强化和集团互斥。
func _exu() -> void:
	_member(Vector2(80, 0))
	var b: Variant = _boss("enemy_exusiai", Vector2.ZERO, false, {"first_skill_delay": 100.0})
	var t: Variant = b.tactics
	b._attack_left = 100.0
	t.timers.bank = 0.0
	b.set_meta(&"battle_formation", true)
	_advance(b, 0.2)
	_check(t.action == &"", "formation reserves skill")
	b.set_meta(&"battle_formation", false)
	_advance(b, 0.1)
	_check(t.action == &"bank" and t.rays.size() == 6 and b.get_meta(&"battle_busy"), "bank telegraphs")
	_advance(b, 2.0)
	_check(b.shots_fired == 9, "three rounds")
	t.reload()
	var hp: float = b.current_hp
	b._apply_resolved_damage(4.0)
	_advance(b, 2.55)
	_check(b.current_hp == hp - 5.0 and not t.loaded and b.shots_fired == 9, "reload vulnerability")
	t.reload()
	t.timers.bank = 0.0
	_advance(b, 6.25)
	_check(b.shots_fired == 21 and not t.loaded, "one bonus bank round")

## 狼影追猎及落剑回收。
func _texas() -> void:
	_member(Vector2(80, 0))
	var b: Variant = _boss("enemy_texas", Vector2.ZERO, true, {"first_skill_delay": 100.0, "dash_distance": 0.0})
	var t: Variant = b.tactics
	b._rain_left = 100.0
	b._attack_left = 100.0
	t.timers.hunt = 0.0
	_advance(b, 1.2)
	_check(t.stage == 2 and t.rays.size() == 4, "cross warning")
	_advance(b, 0.6)
	_check(t.action == &"recover", "recovery")
	_advance(b, 1.0)
	_check(b.data.rain_cooldown == 16.0, "rain cooldown")
	t.new_rain()
	for i: int in range(8):
		t.leave_sword(Vector2(75, i * 7))
	_check(t.swords.size() == 6, "six swords")
	_advance(b, 0.1)
	_check(t.action == &"retrieve", "retrieve warning")
	_advance(b, 0.9)
	_check(t.swords.size() == 5 and not t.retrieval, "one retrieval")
	_advance(b, 4.2)
	_check(t.swords.is_empty(), "five second timeout")

## 可破坏火山口、提前拆除和爆发弹数。
func _eyja() -> void:
	_member(Vector2(90, 0))
	var b: Variant = _boss("enemy_eyjafjalla", Vector2.ZERO, false, {"first_skill_delay": 100.0})
	var t: Variant = b.tactics
	_check(b.data.skill_duration == 5.0 and load(EnemyPaths.config_path("enemy_eyjafjalla")).skill_duration == 6.0, "battle duration only")
	b._attack_left = 100.0
	t.timers.survey = 0.0
	_advance(b, 5.2)
	_check(t.vents.size() == 3 and b.shots_fired == 3, "three slow shots")
	var vent: Variant = t.vents[0]
	_check(vent.current_hp == 12 and vent.collision_layer == 0, "nonblocking vent")
	b.current_hp = 90
	t.timers.eruption = 0.0
	_advance(b, 0.1)
	_check(t.action == &"eruption" and t.rays.size() == 40, "eruption preview")
	vent._take_damage(12.0, null, &"true")
	_advance(b, 0.1)
	_check(t.rays.size() == 32 and vent.is_dead, "destroyed vent removed from preview")
	_advance(b, 2.0)
	_check(t.vents.is_empty() and b.shots_fired == 19, "eight plus two times four")

## 奇点的吸附、偏转、寿命和反重力状态。
func _ange() -> void:
	var member: Variant = _member(Vector2(90, 0))
	member.dev_invincible = false
	var b: Variant = _boss("enemy_angelina", Vector2.ZERO, false, {"first_skill_delay": 100.0})
	var t: Variant = b.tactics
	b._attack_left = 100.0
	t.timers.pull = 0.0
	_advance(b, 1.0)
	_check(is_instance_valid(t.gravity) and member.position.x < 90.0, "gravity pulls")
	_check(is_equal_approx(b.data.field_move_multiplier, 0.56), "slow reduced by 20 percent")
	var bullet: Variant = (load("res://scene/combat/bullet.gd") as Script).new()
	bullet.position = t.gravity.global_position + Vector2(3, 10)
	room.add_child(bullet)
	_advance(b, 0.2)
	_check(bullet.direction.y < 0, "player projectile curved")
	_advance(b, 5.0)
	_check(t.gravity.is_queued_for_deletion(), "gravity expires")
	t.gravity.free()
	t.timers.lift = 0.0
	_advance(b, 1.0)
	_check(not FIELDS.airborne(member) and t.action == &"lift", "lift warning")
	_advance(b, 0.6)
	_check(FIELDS.airborne(member), "lift applied")
	b.set_meta(&"battle_formation", true)
	_check(b.formation_singularity(Vector2(55, 0)) and not b.formation_singularity(Vector2.ZERO), "one formation singularity")

## 真实物理世界：左右两侧分别放置墙和高台，验证反弹、截停和延迟释放。
func _obstacles() -> void:
	for side: int in [-1, 1]:
		var wall: StaticBody2D = StaticBody2D.new()
		wall.collision_layer = 1 if side < 0 else 16
		var shape: CollisionShape2D = CollisionShape2D.new()
		var rect: RectangleShape2D = RectangleShape2D.new()
		rect.size = Vector2(8, 160)
		shape.shape = rect
		wall.add_child(shape)
		wall.position = Vector2(36 * side, 0)
		room.add_child(wall)
	await physics_frame
	await physics_frame
	var b: Variant = _boss("enemy_exusiai")
	var aim: Node2D = Node2D.new()
	room.add_child(aim)
	aim.position = Vector2(90,-12)
	b.tactics._bank(aim)
	_check(b.tactics.rays.size() == 18, "three telegraphs include both reflections")
	b.tactics._end()
	b.tactics._shot(Vector2.ZERO, Vector2.RIGHT, true, 140.0)
	var shot: Variant = get_first_node_in_group(&"enemy_bullet")
	shot.set_physics_process(false)
	for step: int in range(16):
		shot._physics_process(DT)
	_check(shot.bounces == 1 and shot.direction.x < 0 and is_equal_approx(shot.speed, 119.0), "first reflection on platform")
	for step: int in range(33):
		shot._physics_process(DT)
	_check(shot.bounces == 0 and shot.direction.x > 0 and is_equal_approx(shot.speed, 101.15), "second reflection on wall")
	for step: int in range(45):
		if not shot.is_queued_for_deletion():
			shot._physics_process(DT)
	_check(shot.is_queued_for_deletion(), "third impact ends flight")
	var texas: Variant = _boss("enemy_texas")
	texas.tactics._rush(Vector2(100, 0))
	_check(texas.position.x < 32.0 and texas.position.x > 10.0, "rush stops at platform")
	var eyja: Variant = _boss("enemy_eyjafjalla")
	eyja.tactics._survey()
	eyja.tactics._resolve()
	var vents: Array = eyja.tactics.vents
	_check(not vents.is_empty(), "valid vent placement")
	if not vents.is_empty():
		var count: int = vents.size()
		vents[0]._take_damage(12.0, null, &"true")
		await process_frame
		await process_frame
		eyja.tactics._step_vents(DT, false)
		_check(vents.size() == count - 1, "freed vent pruned")

## 不调冷却，完整推进四个真实技能周期，防止某个副技能持续抢占窗口。
func _full_cycles() -> void:
	for key: String in ["exusiai", "texas", "eyjafjalla", "angelina"]:
		_member(Vector2(80, 0))
		var b: Variant = _boss("enemy_" + key, Vector2.ZERO, true)
		b.current_hp = b.max_hp * 0.45
		for frame: int in range(60 * 50):
			b._physics_process(DT)
			if frame % 3 == 0:
				for child: Node in room.get_children():
					if child.is_queued_for_deletion():
						child.free()
					elif child.get_script() != null and (child.get_script() as Script).resource_path.ends_with("operator_sword_burst.gd"):
						child.call("_physics_process", DT * 3.0)
					elif child.is_in_group(&"enemy_bullet"):
						child.free()
			if b.tactics.occupied() and (not b.get_meta(&"battle_busy", false) or b.skill_phase in [&"windup", &"active"]):
				_check(false, key + " overlapping action")
				break
			if is_instance_valid(b.tactics.gravity) and b.tactics.gravity.is_queued_for_deletion():
				b.tactics.gravity.free()
		var wanted: Array = {"exusiai":["bank","reload"], "texas":["hunt","retrieve"], "eyjafjalla":["survey","eruption"], "angelina":["pull","lift"]}[key]
		for event: Dictionary in b.event_log:
			wanted.erase(event.type)
		_check(wanted.is_empty() and b.skill_casts > 0, key + " full skill rotation missing " + str(wanted))
		_clear_room()
