## ===== 第五层清障回归：有敌隔骸、无关残骸、绕路与永久墙 =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node2D = null
var _field: Script = null

## 等待autoload完成后开始。
func _initialize() -> void:
	_run.call_deferred()

## 记录独立断言。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("CHAPTER5_CLEARING_FAIL: " + label)

## 重建真实工具战场。
func _new_field(walls: Array) -> void:
	if is_instance_valid(_room):
		for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
		await process_frame
		_room.queue_free()
		await process_frame
		await process_frame
	_room = _field.call("build", self, walls) as Node2D
	await physics_frame

## 一人真实编队；被动靶保持位置与生命。
func _actor(team: String, id: String, point: Vector2, passive: bool = false) -> Node2D:
	var unit: Node2D = (load("res://scene/chapter4/chapter4_unit.gd") as Script).new() as Node2D
	unit.call("setup", "weak_squad_police4", team, 77)
	unit.call("set_authored_roster", [id])
	unit.position = point
	unit.set("goal_position", Vector2(700, 272))
	_room.add_child(unit)
	var actor: Node2D = (unit.get("members") as Array)[0] as Node2D
	actor.global_position = point
	if passive:
		unit.process_mode = Node.PROCESS_MODE_DISABLED
	return actor

## 真残骸，无出生点的工具场景不触发保护。
func _wreck(point: Vector2, size: Vector2, hp: float) -> Node2D:
	var wreck: Node2D = (load("res://scene/world/destructible_wreck.gd") as Script).new() as Node2D
	wreck.call("setup", "car", hp, size, null)
	wreck.position = point
	_room.add_child(wreck)
	return wreck

## 两阵营隔骸有敌时选实际堵口，并真实清理后继续接敌。
func _combat_block(team: String) -> void:
	await _new_field([[30, 1, 1, 15], [30, 18, 1, 17]])
	var attacker: Node2D = _actor(team, "support_soldier" if team == "support" else "police_melee", Vector2(450, 272))
	var target: Node2D = _actor("enemy" if team == "support" else "support", "police_melee" if team == "support" else "support_defender", Vector2(530, 272), true)
	var decoy: Node2D = _wreck(Vector2(420, 240), Vector2(16, 16), 99.0)
	var blocker: Node2D = _wreck(Vector2(488, 272), Vector2(16, 32), 2.0)
	await physics_frame
	await physics_frame
	_check(attacker.call("choose_target") == blocker, team + " selects actual blocked passage despite live enemy")
	_check(attacker.call("choose_target") != decoy, team + " ignores unrelated closer rubble")
	var cleared: bool = false
	for frame: int in range(1200):
		await physics_frame
		if blocker.get("is_dead") == true:
			cleared = true
			break
	_check(cleared, team + " deals real damage and clears the wreck")
	_check(is_equal_approx(float(decoy.get("current_hp")), 99.0), team + " leaves unrelated rubble intact")
	if is_instance_valid(target) and target.get("is_dead") != true:
		_check(attacker.call("choose_target") == target, team + " returns to enemy after obstacle revision")
	var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").call("for_room", _room) as RefCounted
	_check(not (routes.call("find_path", Vector2(450, 272), Vector2(530, 272)) as PackedVector2Array).is_empty(), team + " route reopens")

## 有绕路、永久墙分隔时都不能误拆无关残骸。
func _non_blockers() -> void:
	for permanent: bool in [false, true]:
		await _new_field([[30, 1, 1, 34]] if permanent else [])
		var attacker: Node2D = _actor("support", "support_soldier", Vector2(450, 272))
		var target: Node2D = _actor("enemy", "police_melee", Vector2(530, 272), true)
		_wreck(Vector2(488, 272), Vector2(16, 32), 99.0)
		await physics_frame
		await physics_frame
		_check(attacker.call("choose_target") == target, "preserves combat target with permanent wall" if permanent else "uses existing detour")

## 炮兵已有合法越障攻击时不强行清障。
func _mortar() -> void:
	await _new_field([[30, 1, 1, 15], [30, 18, 1, 17]])
	var attacker: Node2D = _actor("support", "c5_support_mortar", Vector2(400, 272))
	var target: Node2D = _actor("enemy", "police_melee", Vector2(550, 272), true)
	_wreck(Vector2(488, 272), Vector2(16, 32), 99.0)
	await physics_frame
	await physics_frame
	_check(attacker.call("choose_target") == target, "mortar retains legal indirect attack")

## 顺序执行并清理真实资源。
func _run() -> void:
	_field = load("res://_tools/data/chapter5_tool_field.gd") as Script
	Engine.time_scale = 4.0
	await _combat_block("support")
	await _combat_block("enemy")
	await _non_blockers()
	await _mortar()
	await _mortar_approach()
	_room.queue_free()
	Engine.time_scale = 1.0
	for index: int in range(5):
		await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await process_frame
	print("CHAPTER5_CLEARING_RESULT: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

## 同侧前移便可曲射时，炮手不应因为到不了敌人中心而先拆残骸。
func _mortar_approach() -> void:
	await _new_field([[30, 1, 1, 15], [30, 18, 1, 17]])
	var attacker: Node2D = _actor("support", "c5_support_mortar", Vector2(300, 272))
	var target: Node2D = _actor("enemy", "police_melee", Vector2(550, 272), true)
	var wreck: Node2D = _wreck(Vector2(488, 272), Vector2(16, 32), 99.0)
	await physics_frame
	await physics_frame
	_check(attacker.call("choose_target") == target, "mortar outside range keeps reachable same-side combat target")
	var approach: Vector2 = attacker.get("_combat_approach") as Vector2
	_check(approach.is_finite() and approach.x < 480.0 and approach.distance_to(target.global_position) <= 240.0, "mortar selects legal same-side firing position")
	for frame: int in range(240):
		await physics_frame
		if attacker.global_position.distance_to(target.global_position) <= 240.0:
			break
	_check(attacker.global_position.distance_to(target.global_position) <= 240.0, "mortar really moves into indirect range: pos=%s distance=%.2f approach=%s" % [str(attacker.global_position), attacker.global_position.distance_to(target.global_position), str(attacker.get("_combat_approach"))])
	_check(is_equal_approx(float(wreck.get("current_hp")), 99.0), "mortar never chips unnecessary rubble")
