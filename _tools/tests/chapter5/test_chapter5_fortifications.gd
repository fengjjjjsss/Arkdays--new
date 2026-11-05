## ===== 第五层 P2：堡垒火力、持久残骸、清障与坠毁回归（工具战场） =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_fortifications.gd
extends SceneTree

const FIELD: String = "res://_tools/data/chapter5_tool_field.gd"
var _checks: int = 0
var _failures: int = 0
var _field: Script = null
var _room: Node2D = null

## 等待 autoload。
func _initialize() -> void:
	_run.call_deferred()

## 断言。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CHAPTER5_FORT_FAIL: " + label)

## 逐项执行；可用 CHAPTER5_ONLY 只跑包含该名字的项。
func _run() -> void:
	_field = load(FIELD) as Script
	Engine.time_scale = 2.0
	var only: String = OS.get_environment("CHAPTER5_ONLY")
	for test: String in ["_test_fortress_fire", "_test_fortress_rechecks", "_test_fortress_blockers", "_test_fortress_collapse", "_test_wreck_damage_sources", "_test_pierce_and_flight",
			"_test_clearing_ai", "_test_vehicle_crash", "_test_overlap_push"]:
		if only.is_empty() or test.contains(only):
			await call(test)
	Engine.time_scale = 1.0
	if _room != null:
		_room.queue_free()
	for index: int in range(4):
		await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await process_frame
	print("CHAPTER5_FORT_RESULT: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

## 新工具战场。
func _new_field(walls: Array = []) -> void:
	if _room != null:
		for index: int in range(20):
			await process_frame
		_room.queue_free()
		await process_frame
		await process_frame
	_room = _field.call("build", self, walls) as Node2D
	await physics_frame

## 真实编队（passive=成员不出手）。
func _spawn(template_id: String, team: String, point: Vector2, roster: Array, passive: bool = false) -> Node2D:
	var unit: Node2D = (load("res://scene/chapter4/chapter4_unit.gd") as Script).new() as Node2D
	unit.call("setup", template_id, team, 77)
	unit.call("set_authored_roster", roster)
	unit.position = point
	unit.set("goal_position", point)
	_room.add_child(unit)
	if passive:
		for member: Node in unit.get("members"):
			var data: Resource = (member.get("actor_data") as Resource).duplicate()
			data.set("attacks_enabled", false)
			member.set("actor_data", data)
			member.set("config", data)
	return unit

## Fortress fire targets retain real damage handling while surviving the timed barrage.
func _spawn_fortress_target(point: Vector2) -> Node2D:
	var unit: Node2D = _spawn("c5_support_assault", "support", point, ["support_defender"], true)
	var member: Node2D = _first(unit)
	member.set("current_hp", 1000.0)
	return unit

## Remove the formation without dereferencing members that may have died.
func _free_fortress_target(unit: Variant) -> void:
	if is_instance_valid(unit) and unit is Node:
		(unit as Node).queue_free()

## 首个成员。
func _first(unit: Node) -> Node2D:
	var members: Array = unit.get("members")
	return members[0] as Node2D

## 等待物理帧。
func _wait(frames: int) -> void:
	for index: int in range(frames):
		await physics_frame

## 新残骸。
func _wreck(point: Vector2, size: Vector2, hp: float = 999.0) -> Node2D:
	var wreck: Node2D = (load("res://scene/world/destructible_wreck.gd") as Script).new() as Node2D
	wreck.call("setup", "car", hp, size, null)
	wreck.position = point
	_room.add_child(wreck)
	return wreck

## 堡垒：开战前不开火；前后都有直射火力；眩晕停火；每轮4发点射。
func _test_fortress_fire() -> void:
	await _new_field([[22, 18, 12, 1]])
	var fortress: Node2D = _field.call("fortress", _room, "F0", "steel", Vector2(448, 160))
	await _wait(2)
	_check(fortress.is_in_group(&"enemy") and fortress.is_in_group(&"chapter5_fortress"), "fortress is a real enemy combat target")
	_check(int((fortress as CollisionObject2D).collision_layer) == 1, "fortress body shares the wall layer")
	_check(is_equal_approx(float(fortress.get("current_hp")), 160.0) and is_equal_approx(float(fortress.call("get_defense")), 3.0), "steel fortress 160 HP / 3 armour")
	var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").call("for_room", _room) as RefCounted
	_check(bool(routes.call("is_dynamic_blocked", Vector2i(28, 10))), "fortress footprint blocks the shared ground route grid")
	var front: Node2D = _spawn_fortress_target(Vector2(448, 260))
	await _wait(240)
	_check(int(fortress.get("shots_fired")) == 0, "inactive fortress never fires before the battle starts")
	fortress.call("activate")
	await _wait(150)
	var shots: int = int(fortress.get("shots_fired"))
	_check(shots >= 4 and shots % 4 == 0, "front target receives whole 4-shot bursts (%d)" % shots)
	_free_fortress_target(front)
	await _wait(2)
	var behind: Node2D = _spawn_fortress_target(Vector2(448, 90))
	var before: int = int(fortress.get("shots_fired"))
	await _wait(300)
	_check(int(fortress.get("shots_fired")) > before, "target behind the fortress receives fire")
	_free_fortress_target(behind)
	var covered: Node2D = _spawn_fortress_target(Vector2(448, 312))
	before = int(fortress.get("shots_fired"))
	await _wait(300)
	_check(int(fortress.get("shots_fired")) == before, "wall between muzzle and target blocks direct fire")
	_free_fortress_target(covered)
	var stunned: Node2D = _spawn_fortress_target(Vector2(448, 250))
	fortress.call("apply_stun", 6.0)
	await _wait(2)
	before = int(fortress.get("shots_fired"))
	await _wait(120)
	_check(int(fortress.get("shots_fired")) == before, "stunned fortress ceases fire (%d -> %d)" % [before, int(fortress.get("shots_fired"))])
	_check(is_instance_valid(stunned), "fixture alive")

## 堡垒倒塌：一次摧毁信号、停止出兵、留下一具可清理残骸并撤销本体占格。
func _test_fortress_collapse() -> void:
	await _new_field()
	var fortress: Node2D = _field.call("fortress", _room, "F1", "sandstone", Vector2(448, 160))
	await _wait(2)
	var signals: Array = []
	fortress.connect(&"fortress_destroyed", func(f: Node) -> void: signals.append(f))
	_check(is_equal_approx(float(fortress.get("current_hp")), 130.0) and is_equal_approx(float(fortress.call("get_defense")), 2.5), "sandstone fortress 130 HP / 2.5 armour")
	fortress.call("_take_damage", 9999.0, null, &"direct")
	fortress.call("_take_damage", 9999.0, null, &"direct")
	_check(signals.size() == 1, "destroyed signal emitted exactly once")
	_check(not bool(fortress.call("can_sortie")), "dying fortress cannot release guards")
	await _wait(90)
	var wrecks: Array = get_nodes_in_group(&"chapter5_wreck")
	_check(wrecks.size() == 1 and str(wrecks[0].get("kind")) == "fortress_sandstone" and is_equal_approx(float(wrecks[0].get("max_hp")), 40.0), "one 40 HP sandstone fortress wreck")
	var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").call("for_room", _room) as RefCounted
	_check(not bool(routes.call("is_dynamic_blocked", Vector2i(25, 9))), "fortress-only cells reopen after collapse")
	_check(bool(routes.call("is_dynamic_blocked", Vector2i(28, 10))), "rubble 3x2 footprint blocks its own cells")
	_check(not wrecks[0].is_in_group(&"enemy"), "wreck is neutral, never an enemy target")
	wrecks[0].call("receive_wreck_damage", 999.0, &"direct", "player")
	await _wait(2)
	_check(not bool(routes.call("is_dynamic_blocked", Vector2i(28, 10))), "cleared rubble reopens the route")
	_check(signals.size() == 1, "clearing rubble never re-triggers the fortress event")

## 准备一轮锁定目标的短点射，供逐发确定性验证。
func _prime_burst(fortress: Node2D, target: Node2D) -> void:
	fortress.set("_burst_target", weakref(target))
	fortress.set("_burst_left", 4)

## 四向射口都在实体外；逐发重算方向，并复核射程、有效性、抑制和残骸遮挡。
func _test_fortress_rechecks() -> void:
	await _new_field()
	var fortress: Node2D = _field.call("fortress", _room, "F0", "steel", Vector2(448, 240))
	fortress.set_physics_process(false)
	fortress.call("activate")
	var unit: Node2D = _spawn("c5_support_assault", "support", Vector2(448, 340), ["support_defender"], true)
	unit.set_physics_process(false)
	var target: Node2D = _first(unit)
	target.set_physics_process(false)
	await _wait(2)
	for direction: Vector2 in [Vector2.DOWN, Vector2.UP, Vector2.LEFT, Vector2.RIGHT, Vector2(1, 1).normalized()]:
		target.global_position = fortress.global_position + direction * 110.0
		var muzzle: Vector2 = fortress.call("_muzzle_for", target.global_position)
		var body: Rect2 = fortress.call("rect")
		_check(not body.has_point(muzzle) and muzzle.distance_to(target.global_position) < fortress.global_position.distance_to(target.global_position), "muzzle outside body on target side: %s" % str(direction))
		_check(bool(fortress.call("_can_fire_at", target)) and fortress.call("_pick_target") == target, "full-circle acquisition: %s" % str(direction))
		_prime_burst(fortress, target)
		var before: int = int(fortress.get("shots_fired"))
		fortress.call("_fire_once")
		_check(int(fortress.get("shots_fired")) == before + 1, "full-circle projectile: %s" % str(direction))
	var before: int = int(fortress.get("shots_fired"))
	target.global_position = Vector2(800, 240)
	fortress.call("_fire_once")
	_check(int(fortress.get("shots_fired")) == before and int(fortress.get("_burst_left")) == 0, "moving out of range cancels remaining burst")
	target.global_position = Vector2(548, 240)
	_prime_burst(fortress, target)
	fortress.call("apply_stun", 3.0)
	fortress.call("_fire_once")
	_check(int(fortress.get("shots_fired")) == before and int(fortress.get("_burst_left")) == 0, "suppression rechecked immediately before each projectile")
	fortress.call("_advance_effect_status", 4.0)
	_prime_burst(fortress, target)
	target.set("is_dead", true)
	fortress.call("_fire_once")
	_check(int(fortress.get("shots_fired")) == before and int(fortress.get("_burst_left")) == 0, "dead target cancels burst")
	target.set("is_dead", false)
	_prime_burst(fortress, target)
	target.queue_free()
	await _wait(2)
	fortress.call("_fire_once")
	_check(int(fortress.get("shots_fired")) == before and int(fortress.get("_burst_left")) == 0, "freed target cancels burst safely")

## 墙、其他堡垒与残骸挡线；紧邻射口的薄障碍不会被枪口位移越过。
func _test_fortress_blockers() -> void:
	await _new_field([[28, 16, 1, 1]])
	var fortress: Node2D = _field.call("fortress", _room, "F0", "steel", Vector2(448, 230))
	fortress.set_physics_process(false)
	fortress.call("activate")
	var unit: Node2D = _spawn("c5_support_assault", "support", Vector2(448, 330), ["support_defender"], true)
	unit.set_physics_process(false)
	var target: Node2D = _first(unit)
	target.set_physics_process(false)
	target.global_position = Vector2(456, 330)
	await _wait(2)
	_check(not bool(fortress.call("_can_fire_at", target)), "wall beyond lower muzzle blocks fire")
	target.global_position = Vector2(548, 230)
	var other: Node2D = _field.call("fortress", _room, "F1", "sandstone", Vector2(516, 230))
	other.set_physics_process(false)
	await _wait(2)
	_check(not bool(fortress.call("_can_fire_at", target)), "another fortress blocks acquisition")
	other.queue_free()
	await _wait(2)
	_check(bool(fortress.call("_can_fire_at", target)), "clear shot before new rubble appears")
	_prime_burst(fortress, target)
	fortress.call("_fire_once")
	var before: int = int(fortress.get("shots_fired"))
	_wreck(Vector2(510, 230), Vector2(8, 32))
	await _wait(2)
	fortress.call("_fire_once")
	_check(int(fortress.get("shots_fired")) == before and int(fortress.get("_burst_left")) == 0, "new rubble between burst shots cancels remaining fire")
	target.global_position = Vector2(348, 230)
	_wreck(Vector2(415, 230), Vector2(1, 32))
	await _wait(2)
	_check(not bool(fortress.call("_can_fire_at", target)), "thin blocker between body edge and muzzle cannot be skipped")
	target.global_position = fortress.global_position
	_check(not bool(fortress.call("_can_fire_at", target)), "target inside fortress never causes an internal projectile")

## 双方各类伤害都能清骸：玩家子弹、敌我实体弹、炮弹落点、近战与自爆；0防0法抗。
func _test_wreck_damage_sources() -> void:
	await _new_field()
	var wreck: Node2D = _wreck(Vector2(480, 288), Vector2(48, 32), 200.0)
	await _wait(2)
	var bullet: Node2D = (load("res://scene/bullet.tscn") as PackedScene).instantiate() as Node2D
	bullet.set("damage", 2.0)
	_room.add_child(bullet)
	bullet.global_position = Vector2(400, 288)
	bullet.call("setup", Vector2.RIGHT)
	await _wait(30)
	_check(is_equal_approx(float(wreck.get("current_hp")), 198.0), "player bullet chips 2 HP with no armour")
	for team: String in ["enemy", "support"]:
		var shot: Node2D = (load("res://scene/chapter4/chapter4_projectile.gd") as Script).new() as Node2D
		shot.set("attacker_team", team)
		shot.set("speed", 160.0)
		shot.call("setup", Vector2.LEFT, 1.5)
		shot.set("damage_kind", &"spell" if team == "support" else &"projectile")
		_room.add_child(shot)
		shot.global_position = Vector2(560, 288)
		await _wait(40)
	_check(is_equal_approx(float(wreck.get("current_hp")), 195.0), "enemy and friendly projectiles (incl. spell) both damage it (hp %.2f)" % float(wreck.get("current_hp")))
	var shell: Node2D = (load("res://scene/chapter4/chapter4_shell.gd") as Script).new() as Node2D
	var source: Node2D = _first(_spawn("c5_weak_squad_mortar_cover5", "enemy", Vector2(200, 100), ["c5_police_mortar"], true))
	shell.set("source", source)
	shell.set("start", Vector2(200, 100))
	shell.set("landing", Vector2(480, 320))
	shell.set("damage", 2.5)
	shell.set("duration", 0.2)
	shell.set("blast_radius", 28.0)
	_room.add_child(shell)
	await _wait(40)
	_check(is_equal_approx(float(wreck.get("current_hp")), 192.5), "mortar blast over cover damages the wreck (hp %.2f)" % float(wreck.get("current_hp")))
	var melee: Node2D = _spawn("c5_support_assault", "support", Vector2(446, 288), ["support_soldier"])
	_first(melee).set("combat_target", wreck)
	_first(melee).call("perform_attack", wreck)
	await _wait(60)
	_check(float(wreck.get("current_hp")) < 192.5, "humanoid melee reaches the wreck surface (hp %.2f)" % float(wreck.get("current_hp")))
	var hp: float = float(wreck.get("current_hp"))
	var bomber: Node2D = _spawn("c5_strong_squad_breach5", "enemy", Vector2(520, 320), ["c5_bomber_elite"], true)
	_first(bomber).call("self_destruct")
	await _wait(4)
	_check(is_equal_approx(float(wreck.get("current_hp")), hp - 1.0), "bomber blast hits the wreck once (hp %.2f from %.2f)" % [float(wreck.get("current_hp")), hp])
	var log: Dictionary = wreck.get("damage_log")
	_check(log.has("direct") and log.has("projectile") and log.has("spell") and log.has("explosion"), "damage log records every kind: %s" % str(log.keys()))

## 穿透弹在残骸处受阻；飞行单位越过残骸，地面单位绕行。
func _test_pierce_and_flight() -> void:
	await _new_field()
	_wreck(Vector2(480, 288), Vector2(16, 48))
	var behind: Node2D = _spawn("weak_squad_police4", "enemy", Vector2(530, 288), ["police_melee"], true)
	await _wait(2)
	var bullet: Node2D = (load("res://scene/bullet.tscn") as PackedScene).instantiate() as Node2D
	bullet.set("damage", 3.0)
	bullet.set("pierce_remaining", 3)
	_room.add_child(bullet)
	bullet.global_position = Vector2(420, 288)
	bullet.call("setup", Vector2.RIGHT)
	await _wait(30)
	_check(is_equal_approx(float(_first(behind).get("current_hp")), float(_first(behind).get("max_hp"))), "piercing bullet stops at the wreck (hp %.1f/%.1f)" % [float(_first(behind).get("current_hp")), float(_first(behind).get("max_hp"))])
	var flyer: Node2D = _spawn("c5_support_assault", "support", Vector2(420, 288), ["yaoguai"])
	flyer.set("goal_position", Vector2(560, 288))
	var walker: Node2D = _spawn("c5_support_assault", "support", Vector2(420, 300), ["support_soldier"])
	walker.set("goal_position", Vector2(560, 300))
	for frame: int in range(400):
		await physics_frame
		if frame % 50 == 0 and OS.get_environment("CHAPTER5_DEBUG") == "1":
			var flight: RefCounted = _first(flyer).get("_flight") as RefCounted
			print("flyer ", _first(flyer).global_position, " anchor ", flyer.get("anchor_position"), " vel ", _first(flyer).get("velocity"), " hover ", flight.call("can_hover", _first(flyer), _first(flyer).global_position), " escape ", flight.get("_escape"), " landing ", flight.get("_landing"), " offset ", _first(flyer).get("formation_offset"))
	_check(_first(flyer).global_position.x > 500.0, "aircraft fly over the wreck (%s)" % str(_first(flyer).global_position))
	_check(_first(walker).global_position.x > 500.0, "ground support walks around the wreck")
	var rect: Rect2 = Rect2(Vector2(472, 264), Vector2(16, 48))
	_check(not rect.has_point(_first(walker).global_position), "ground body never inside the wreck")

## 残骸堵死唯一通道：没有敌人时，敌我双方人形AI都会主动清障，清掉后通行。
func _test_clearing_ai() -> void:
	for team: String in ["support", "enemy"]:
		await _new_field([[30, 1, 1, 15], [30, 18, 1, 17]])
		var wreck: Node2D = _wreck(Vector2(488, 272), Vector2(16, 32), 8.0)
		var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").call("for_room", _room) as RefCounted
		await _wait(2)
		_check((routes.call("find_path", Vector2(300, 272), Vector2(700, 272)) as PackedVector2Array).is_empty(), team + ": corridor fully sealed by the wreck")
		var template: String = "c5_support_assault" if team == "support" else "weak_squad_police4"
		var unit: Node2D = _spawn(template, team, Vector2(300, 272), ["support_soldier"] if team == "support" else ["police_melee"])
		unit.set("goal_position", Vector2(700, 272))
		var cleared: bool = false
		for frame: int in range(900):
			await physics_frame
			unit.set("goal_position", Vector2(700, 272))
			if bool(wreck.get("is_dead")):
				cleared = true
				break
		_check(cleared, team + " humanoid AI clears the blocking wreck without player help (hp %.1f pos %s target %s)" % [float(wreck.get("current_hp")), str(_first(unit).global_position), str(_first(unit).get("combat_target"))])
		_check(not (routes.call("find_path", Vector2(300, 272), Vector2(700, 272)) as PackedVector2Array).is_empty(), team + ": route reopened after clearing")

## 精英车机：坠毁危险阶段只爆一次，结束后登记一具持久残骸；清理不再爆炸。
func _test_vehicle_crash() -> void:
	await _new_field()
	var heli: Node2D = _spawn("c5_strong_group_elite_air8", "enemy", Vector2(400, 300), ["c5_helicopter_elite"], true)
	var victim: Node2D = _spawn("c5_support_assault", "support", Vector2(412, 312), ["support_defender"], true)
	await _wait(3)
	var before: float = float(_first(victim).get("current_hp"))
	_first(heli).call("_take_damage", 9999.0, null, &"direct")
	await _wait(10)
	_check(not get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty() and get_nodes_in_group(&"chapter5_wreck").is_empty(), "crash hazard phase precedes the persistent wreck")
	await _wait(120)
	var after_crash: float = float(_first(victim).get("current_hp"))
	_check(after_crash < before, "crash explosion damages nearby support once")
	var wrecks: Array = get_nodes_in_group(&"chapter5_wreck")
	_check(wrecks.size() == 1 and str(wrecks[0].get("kind")) == "helicopter" and is_equal_approx(float(wrecks[0].get("max_hp")), 28.0), "one persistent 28 HP helicopter wreck")
	_check(get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty(), "crash hazard finished")
	var airframe: Node2D = wrecks[0] as Node2D
	var art: Texture2D = airframe.get("texture") as Texture2D
	var scaled: Vector2 = art.get_size() * (airframe.get("visual_scale") as Vector2).abs()
	_check(scaled.is_equal_approx(airframe.get("footprint") as Vector2) and airframe.get("visual_offset") == Vector2.ZERO, "wreck art stays inside its collision footprint (%s)" % str(scaled))
	_check(bool(airframe.get("burning")) and airframe.get_node_or_null("Smoke") != null, "persistent elite wreck burns and smokes")
	wrecks[0].call("receive_wreck_damage", 99.0, &"direct", "player")
	await _wait(10)
	_check(not bool(airframe.get("burning")) and airframe.get_node_or_null("Smoke") == null, "clearing the wreck puts the fire out")
	_check(is_equal_approx(float(_first(victim).get("current_hp")), after_crash), "clearing the airframe never repeats the crash explosion")
	var car: Node2D = _spawn("c5_strong_group_elite_car6", "enemy", Vector2(700, 200), ["c5_armored_car_elite"], true)
	await _wait(3)
	_first(car).call("_take_damage", 9999.0, null, &"direct")
	await _wait(120)
	var kinds: Array = []
	for node: Node in get_nodes_in_group(&"chapter5_wreck"):
		kinds.append(str(node.get("kind")))
	_check(kinds == ["car"], "elite car leaves exactly one 24 HP car wreck: %s" % str(kinds))
	var ordinary: Node2D = _spawn("weak_group_car1_police6", "enemy", Vector2(200, 450), ["armored_car"], true)
	await _wait(3)
	_first(ordinary).call("_take_damage", 9999.0, null, &"direct")
	await _wait(120)
	_check(get_nodes_in_group(&"chapter5_wreck").size() == 1, "ordinary Floor 4 vehicles keep the short-lived crash rule")

## 残骸生成时把重叠角色沿最近合法边推出，不夹进碰撞体。
func _test_overlap_push() -> void:
	await _new_field()
	var unit: Node2D = _spawn("c5_support_assault", "support", Vector2(480, 290), ["support_soldier"], true)
	await _wait(3)
	var wreck: Node2D = _wreck(Vector2(480, 288), Vector2(48, 32))
	await _wait(2)
	var rect: Rect2 = Rect2(Vector2(456, 272), Vector2(48, 32))
	_check(not rect.has_point(_first(unit).global_position), "overlapping actor pushed out of the new wreck")
	_check(_first(unit).global_position.distance_to(Vector2(480, 290)) < 40.0, "pushed to the nearest legal edge, not another battle line")
	_check(is_instance_valid(wreck), "fixture")
