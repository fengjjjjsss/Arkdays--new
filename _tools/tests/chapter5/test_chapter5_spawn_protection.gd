## ===== 固定出生区禁生持久残骸：真实物理、网格与推人顺序专项 =====
## Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_spawn_protection.gd
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node2D = null
var _field: Script = null
var _wreck_script: Script = null

## 等待autoload就绪。
func _initialize() -> void:
	_run.call_deferred()

## 汇总断言，不提前跳过清理。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CHAPTER5_SPAWN_FAIL: " + label)

## 依次核对红蓝门、门权变化、卫队出口和固定开局点。
func _run() -> void:
	_field = load("res://_tools/data/chapter5_tool_field.gd") as Script
	_wreck_script = load("res://scene/world/destructible_wreck.gd") as Script
	for blue: bool in [false, true]:
		await _new_field()
		var door: Node2D = _field.call("door", _room, "Gate", Vector2i(15, 8), blue, "front", Vector2(64, 0)) as Node2D
		var point: Vector2 = door.global_position + (door.get("spawn_offset") as Vector2)
		for captured: bool in [false, true]:
			door.set("captured", captured)
			await _exercise(point, 20.0, "gate blue=%s captured=%s" % [blue, captured])
		await _candidate(door.global_position, Vector2(8, 8), false, "door art without spawn offset stays available")
	await _new_field()
	var fortress: Node2D = _field.call("fortress", _room, "F0", "steel", Vector2(448, 160)) as Node2D
	var exit_point: Vector2 = fortress.call("door_point") as Vector2
	await _exercise(exit_point, 18.0, "fortress sortie")
	await _candidate(Vector2(448, 164.8), Vector2(48, 32), false, "ordinary fortress rubble remains outside its own sortie clearance")
	fortress.queue_free()
	await process_frame
	await _exercise(exit_point, 18.0, "destroyed fortress sortie remains protected")
	await _new_field()
	var encounter: Resource = _field.call("encounter", []) as Resource
	var supports: Array[Dictionary] = [{"template": "c5_support_assault", "point": [480.0, 288.0]}]
	encounter.set("initial_supports", supports)
	_room.set("encounter", encounter)
	await _exercise(Vector2(480, 288), 18.0, "initial support")
	await _candidate(Vector2(700, 400), Vector2(48, 32), false, "ordinary battlefield stays available")
	await _new_field()
	await _candidate(Vector2(480, 288), Vector2(48, 32), false, "tool field without authored spawn data remains supported")
	await _test_death_paths()
	await _finish()

## 出生区拒生只影响最终残骸：堡垒死亡事件、车机坠毁危险与伤害照常结算。
func _test_death_paths() -> void:
	await _new_field()
	_field.call("door", _room, "Gate", Vector2i(24, 8), true, "front", Vector2(56, 24))
	var point: Vector2 = Vector2(448, 160)
	var fortress: Node2D = _field.call("fortress", _room, "F0", "steel", point) as Node2D
	var signals: Array = []
	fortress.connect(&"fortress_destroyed", func(value: Node) -> void: signals.append(value))
	fortress.call("_take_damage", 9999.0, null, &"direct")
	_check(signals.size() == 1 and not bool(fortress.call("can_sortie")), "protected fortress dies and emits its event exactly once")
	for index: int in range(120):
		await physics_frame
	_check(get_nodes_in_group(&"chapter5_wreck").is_empty(), "fortress death path suppresses protected persistent rubble")
	await _candidate(point + Vector2(0, 40), Vector2(8, 8), true, "first fortress wreck preserves sortie zone after actual death")
	for id: String in ["c5_helicopter_elite", "c5_armored_car_elite"]:
		await _new_field()
		_field.call("door", _room, "Gate", Vector2i(24, 8), true, "front", Vector2(56, 24))
		var vehicle: Node2D = _unit(id, "enemy", point)
		var victim: Node2D = _unit("support_defender", "support", point + Vector2(12, 12))
		var hp: float = float(victim.get("current_hp"))
		vehicle.call("_take_damage", 9999.0, null, &"direct")
		await process_frame
		_check(not get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty(), id + ": temporary crash phase retained")
		for index: int in range(130):
			await physics_frame
		_check(get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty(), id + ": temporary crash completes")
		_check(get_nodes_in_group(&"chapter5_wreck").is_empty(), id + ": no persistent wreck on gate spawn")
		if id == "c5_helicopter_elite":
			_check(float(victim.get("current_hp")) < hp, "protected helicopter still deals its crash damage")

## 单成员真实编队；冻结移动以便确定坠毁范围，保留死亡与动画处理。
func _unit(id: String, team: String, point: Vector2) -> Node2D:
	var unit: Node2D = (load("res://scene/chapter4/chapter4_unit.gd") as Script).new() as Node2D
	unit.call("setup", "c5_support_assault", team, 77)
	unit.call("set_authored_roster", [id])
	unit.position = point
	_room.add_child(unit)
	unit.set_physics_process(false)
	var members: Array = unit.get("members")
	var actor: Node2D = members[0] as Node2D
	actor.set_physics_process(false)
	return actor
## 每类残骸检查中心、中心在外但足迹侵入、刚好在外与斜角外侧。
func _exercise(point: Vector2, radius: float, label: String) -> void:
	for kind: String in ["car", "helicopter", "fortress_steel", "fortress_sandstone"]:
		await _candidate(point, Vector2(48, 32), true, label + " " + kind + " center", kind)
		await _candidate(point + Vector2(radius + 23.0, 0), Vector2(48, 32), true, label + " " + kind + " footprint edge", kind)
		await _candidate(point + Vector2(radius + 25.0, 0), Vector2(48, 32), false, label + " " + kind + " outside", kind)
		await _candidate(point + Vector2(24.0 + radius * 0.8, 16.0 + radius * 0.8), Vector2(48, 32), false, label + " " + kind + " diagonal outside", kind)

## 创建真实残骸并核对物理层、动态占格与相交角色位置；测试后释放占格。
func _candidate(point: Vector2, size: Vector2, blocked: bool, label: String, kind: String = "car") -> void:
	var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").call("for_room", _room) as RefCounted
	var cells: Array[Vector2i] = routes.call("cells_in_rect", Rect2(point - size * 0.5, size))
	var before: Dictionary = {}
	for cell: Vector2i in cells:
		before[cell] = bool(routes.call("is_dynamic_blocked", cell))
	var actor: CharacterBody2D = CharacterBody2D.new()
	actor.add_to_group(&"player")
	actor.position = point
	_room.add_child(actor)
	var wreck: Node2D = _wreck_script.new() as Node2D
	wreck.call("setup", kind, 50.0, size, null)
	wreck.position = point
	_room.add_child(wreck)
	_check(wreck.is_queued_for_deletion() == blocked, label + ": generation decision")
	if blocked:
		_check(actor.global_position == point, label + ": rejected before pushing actors")
		_check(wreck.get_child_count() == 0 and not wreck.is_in_group(&"chapter5_wreck"), label + ": no shape/art/group registered")
		_check((wreck.get("blocked_cells") as Array).is_empty(), label + ": no grid registration")
	else:
		_check(not (wreck.get("blocked_cells") as Array).is_empty(), label + ": normal route blocking retained")
	await physics_frame
	await process_frame
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 0.1
	query.shape = circle
	query.transform = Transform2D(0.0, point)
	query.collision_mask = 1
	var hits: Array[Dictionary] = _room.get_world_2d().direct_space_state.intersect_shape(query)
	var wreck_hit: bool = false
	for hit: Dictionary in hits:
		if (hit["collider"] as Node).has_method(&"receive_wreck_damage"):
			wreck_hit = true
	_check(wreck_hit == not blocked, label + ": actual world collision")
	if blocked:
		for cell: Vector2i in cells:
			_check(bool(routes.call("is_dynamic_blocked", cell)) == bool(before[cell]), label + ": rejected cells unchanged")
	else:
		wreck.call("clear")
		_check(bool(wreck.get("is_dead")), label + ": normal clearing retained")
		wreck.queue_free()
	actor.queue_free()
	await process_frame

## 工具房不依赖Chapter5Room，等待物理世界同步。
func _new_field() -> void:
	if _room != null:
		_room.queue_free()
		await process_frame
		await process_frame
	_room = _field.call("build", self) as Node2D
	await physics_frame

## 清理房间及音频，避免工具回归退出残留。
func _finish() -> void:
	_room.queue_free()
	for index: int in range(4):
		await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await process_frame
	print("CHAPTER5_SPAWN_RESULT: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)