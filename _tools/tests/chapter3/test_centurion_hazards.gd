## ===== Real centurion damage, world physics and actor AI behavior =====
extends SceneTree

var _checks: int = 0 ## Assertions actually executed.
var _failures: int = 0 ## Nonzero failures set process status.

## Instrument zero-damage ring calls without replacing the attack implementation.
class WaveActor extends Node2D:
	var current_hp: float = 5.0
	var is_downed: bool = false
	var waves: int = 0
	var is_dead: bool = false
	var inspirations: int = 0
	## A wave must never reach this damage entry point.
	func take_damage(amount: float, _kind: StringName = &"direct") -> void:
		current_hp -= amount
	## Count actual zero-damage displacement calls（推力默认值跟随 player.gd 的 8px 口径）。
	func receive_centurion_wave(_origin: Vector2, _force: float = 8.0) -> void:
		waves += 1
	## Count inspiration calls, retaining their agreed values.
	func apply_centurion_inspiration(seconds: float, multiplier: float) -> void:
		if seconds == 5.0 and multiplier == 1.25:
			inspirations += 1

## Wait until project autoloads exist before loading gameplay classes.
func _initialize() -> void:
	_run.call_deferred()

## Collect all assertion failures rather than silently continuing to a success claim.
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CENTURION_HAZARD_FAIL " + label)

## Create actual attack nodes using the public boss integration interface.
func _hazard(room: Node2D, attack: String, point: Vector2, heading: Vector2, options: Dictionary = {}) -> Node2D:
	var hazard: Node2D = load("res://scene/effects/centurion_hazard.gd").new() as Node2D
	hazard.call("configure", attack, point, heading, room, options)
	room.add_child(hazard)
	return hazard

## Construct the real Player scene and disable unrelated input when testing impacts.
func _actor(room: Node2D, role: String = "") -> Variant:
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	if not role.is_empty():
		actor.set_script(load("res://scene/actors/skull_actor.gd" if role == "skullshatterer" else "res://scene/actors/squad_actor.gd"))
		actor.set("role_id", role)
		actor.set("is_controlled", false)
	actor.position = Vector2(100, 100)
	room.add_child(actor)
	actor.shield_cells = 0
	return actor

## Execute real scene clocks, collision casts, shared damage and four AI entry points.
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	var audio: Node = root.get_node("AudioManager")
	var silent_pool: Array[AudioStreamPlayer] = []
	audio.set("_sfx_pool", silent_pool)
	if "--solo-pillar-audit" in OS.get_cmdline_user_args():
		for audit_index: int in range(20):
			seed(audit_index)
			await _ai_case("solo", "pillar")
		print("CENTURION_SOLO_PILLAR_AUDIT checks=%d failures=%d" % [_checks, _failures])
		quit(1 if _failures > 0 else 0)
		return
	await _reduced_pillar_case()
	await _visual_footprint_case()
	await _wave_case()
	await _damage_case()
	await _wall_case()
	await _fire_case()
	await _fire_fade_case()
	await _extra_case()
	await _initial_wall_case()
	await _orphan_attack_case()
	for role: String in ["w", "kingslayer", "skullshatterer", "solo"]:
		for attack: String in ["pillar", "wave", "blade", "sweep", "roaming_fire"]:
			await _ai_case(role, attack)
	await process_frame
	print("CENTURION_HAZARD_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

## Test expanding wave once-only delivery, harmless allies and phase-dependent inspiration.
func _wave_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var ally: WaveActor = WaveActor.new()
	ally.position = Vector2(130, 100)
	room.add_child(ally)
	ally.add_to_group(&"player")
	var enemy: WaveActor = WaveActor.new()
	enemy.position = Vector2(140, 100)
	room.add_child(enemy)
	enemy.add_to_group(&"enemy")
	_hazard(room, "wave", Vector2(100, 100), Vector2.RIGHT, {"warning_duration": 0.05, "inspire": true})
	for frame: int in range(45):
		await physics_frame
	_check(ally.current_hp == 5.0 and ally.waves == 1, "wave deals no damage and hits each ally once")
	_check(enemy.inspirations == 1, "phase one wave inspires enemy once with speed/attack multiplier")
	_hazard(room, "wave", Vector2(100, 100), Vector2.RIGHT, {"warning_duration": 0.05})
	for frame: int in range(45):
		await physics_frame
	_check(ally.waves == 2 and enemy.inspirations == 1, "phase two wave still pushes without inspiration")
	room.queue_free()
	await process_frame

## Actual Player invulnerability governs pillar, blade and sequential slash contacts.
func _damage_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var actor: Variant = _actor(room)
	actor.set_physics_process(false)
	actor.is_invincible = false
	var hp: float = actor.current_hp
	_hazard(room, "pillar", actor.position, Vector2.RIGHT, {"warning_duration": 0.05})
	for frame: int in range(45):
		await physics_frame
	_check(actor.current_hp == hp - 0.5, "pillar actual damage exactly once")
	_hazard(room, "pillar", actor.position, Vector2.RIGHT, {"warning_duration": 0.05})
	for frame: int in range(45):
		await physics_frame
	_check(actor.current_hp == hp - 0.5, "pillar honors Player invulnerability")
	actor.is_invincible = false
	_hazard(room, "blade", Vector2(60, 100), Vector2.RIGHT)
	for frame: int in range(80):
		await physics_frame
	_check(actor.current_hp == hp - 1.5, "finite growing blade damages real Player once")
	_hazard(room, "sweep", Vector2(80, 100), Vector2.RIGHT, {"warning_duration": 0.0, "radius": 32.0, "duration": 0.25})
	for frame: int in range(20):
		await physics_frame
	_check(actor.current_hp == hp - 1.5, "subsequent melee slash respects existing invulnerability")
	room.queue_free()
	await process_frame

## Finite projectiles disappear at genuine layer-one walls and skip the ally behind them.
func _wall_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var actor: Variant = _actor(room)
	actor.position = Vector2(160, 100)
	actor.set_physics_process(false)
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.position = Vector2(120, 100)
	var shape: CollisionShape2D = CollisionShape2D.new()
	var box: RectangleShape2D = RectangleShape2D.new()
	box.size = Vector2(12, 100)
	shape.shape = box
	wall.add_child(shape)
	room.add_child(wall)
	await physics_frame
	var hp: float = actor.current_hp
	var blade: Node2D = _hazard(room, "blade", Vector2(60, 100), Vector2.RIGHT)
	_check(float(blade.call("ai_danger_at", actor.position, Vector2.ZERO, 1.0)) == 0.0, "blade AI prediction respects wall")
	for frame: int in range(50):
		await physics_frame
	_check(not is_instance_valid(blade), "blade disappears on actual wall")
	_check(actor.current_hp == hp, "blade cannot damage through actual wall")
	room.queue_free()
	await process_frame

## Wandering fire travels quickly, gently changes heading, respects invulnerability and expires.
func _fire_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var actor: Variant = _actor(room)
	actor.position = Vector2(0, 100)
	actor.set_physics_process(false)
	var fire: Node2D = _hazard(room, "roaming_fire", Vector2.ZERO, Vector2.RIGHT, {"warning_duration": 0.0, "duration": 2.0})
	for frame: int in range(20):
		await physics_frame
	_check(fire.position.length() > 18.0 and fire.position.length() < 30.0, "fire travels actual 75 px/s")
	_check((fire.get("direction") as Vector2).y > 0.4 and (fire.get("direction") as Vector2).x > 0.7, "fire weakly corrects heading instead of exact pursuit")
	var held: Vector2 = fire.get("direction") as Vector2
	actor.position = Vector2(200, -100)
	for frame: int in range(20):
		await physics_frame
	_check((fire.get("direction") as Vector2).is_equal_approx(held), "fire travels straight between intermittent corrections")
	actor.position = fire.position
	actor.is_invincible = true
	var hp: float = actor.current_hp
	for frame: int in range(10):
		await physics_frame
	_check(actor.current_hp == hp, "fire contact honors real Player invulnerability")
	for frame: int in range(90):
		await physics_frame
	_check(not is_instance_valid(fire), "fire active lifetime expires")
	room.queue_free()
	await process_frame

## 三阶段火柱收尾：不是瞬间消失，而是迅速收缩消失（用户要求）；收缩期间不再伤害。
func _fire_fade_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var actor: Variant = _actor(room)
	actor.position = Vector2(0, 400) ## 先站远处，避免活动窗口的正常伤害混进"收缩期不扣血"的判定。
	actor.set_physics_process(false)
	var fire: Node2D = _hazard(room, "roaming_fire", Vector2.ZERO, Vector2.RIGHT, {"warning_duration": 0.0, "duration": 0.4})
	## 活动窗口内必须是完整形态。
	for frame: int in range(6):
		await physics_frame
	_check(is_instance_valid(fire), "roaming fire lives through its active window")
	_check(is_equal_approx(float(fire.call("visual_scale")), 1.0), "roaming fire is full size while raging")
	## 等它进入收缩窗口：节点必须还在，只是缩小。
	var entered: bool = false
	for frame: int in range(90):
		await physics_frame
		if not is_instance_valid(fire):
			break
		if float(fire.call("visual_scale")) < 1.0:
			entered = true
			break
	_check(entered, "roaming fire enters a shrink window instead of vanishing instantly")
	if entered:
		_check(float(fire.get("_fade_left")) > 0.0, "shrink window is flagged on the hazard")
		## 收缩期间不再伤害：站进火里，接触节奏不能被重置。
		actor.position = fire.position
		actor.set("invincible_time_left", 0.0)
		var contact_before: float = float(fire.get("_contact_left"))
		var hp: float = actor.current_hp
		for frame: int in range(6):
			await physics_frame
			if not is_instance_valid(fire):
				break
		if is_instance_valid(fire):
			_check(is_equal_approx(float(fire.get("_contact_left")), contact_before), "shrinking fire stops its contact cadence")
		_check(actor.current_hp == hp, "shrinking fire no longer deals damage")
	## 收缩结束后彻底消失。
	for frame: int in range(30):
		await physics_frame
	_check(not is_instance_valid(fire), "roaming fire is gone once the shrink finishes")
	room.queue_free()
	await process_frame

## All three actual squad brains and solo controller physically leave a pillar warning.
func _ai_case(role: String, attack: String) -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var actor: Variant = _actor(room, "" if role == "solo" else role)
	var brain: Node = load("res://scene/squad/ai_controller.gd" if role == "solo" else "res://scene/squad/squad_ai.gd" if role == "w" else "res://scene/squad/kingslayer_ai.gd" if role == "kingslayer" else "res://scene/squad/skull_ai.gd").new() as Node
	brain.set("target_body", actor)
	room.add_child(brain)
	if role == "solo":
		brain.set("enabled", true)
	var offset: Vector2 = Vector2(60, 0) if attack == "wave" or attack == "blade" else Vector2(20, 0) if attack == "sweep" else Vector2.ZERO
	var options: Dictionary = {"warning_duration": 0.8, "radius": 32.0, "duration": 0.25} if attack == "sweep" else {}
	var hazard: Node2D = _hazard(room, attack, actor.position - offset, Vector2.RIGHT, options)
	var hp: float = actor.current_hp
	var begin: Vector2 = actor.position
	var origin: Vector2 = hazard.global_position
	var impact_position: Vector2 = Vector2(INF, INF)
	var impact_radius: float = float(hazard.get("radius"))
	var max_displacement: float = 0.0
	for frame: int in range(75):
		await physics_frame
		max_displacement = maxf(max_displacement, actor.position.distance_to(begin))
		if attack == "pillar" and not impact_position.is_finite() and is_instance_valid(hazard) and bool(hazard.get("_fired")):
			impact_position = actor.global_position
	# A harmless spent pillar permits normal movement back in; safety is checked at impact.
	# 柱子以外的招式用**过程中的最大位移**：AI 闪开后回到自己的站位是更好的行为，只看末位置会把它判成"没动"。
	var escaped: bool
	if attack == "pillar":
		escaped = impact_position.is_finite() and impact_position.distance_to(origin) > impact_radius
	else:
		escaped = max_displacement > (10.0 if attack == "blade" else 15.0)
	_check(escaped, role + " " + attack + " real AI physically exits centurion warning before impact")
	_check(actor.current_hp == hp, role + " " + attack + " real AI avoids actual damage")
	print("CENTURION_AI_CASE role=%s attack=%s begin=%s origin=%s impact=%s impact_distance=%.2f radius=%.1f final=%s displacement=%.1f max_move=%.1f hp=%.1f->%.1f" % [role, attack, begin, origin, impact_position, impact_position.distance_to(origin) if impact_position.is_finite() else -1.0, impact_radius, actor.global_position, actor.position.distance_to(begin), max_displacement, hp, actor.current_hp])
	room.queue_free()
	await process_frame

## Additional real height-independent hits, finite range, charge following and fire bounce.
func _extra_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var actor: Variant = _actor(room, "skullshatterer")
	actor.set_physics_process(false)
	actor.set("is_elevated", true)
	actor.is_invincible = false
	var hp: float = actor.current_hp
	_hazard(room, "blade", Vector2(60, 100), Vector2.RIGHT)
	for frame: int in range(80):
		await physics_frame
	## 剑气按远程物理伤害结算：碎骨基础防御 1 将原始 1 点压到最低 0.5 点。
	_check(actor.current_hp == hp - 0.5, "blade strikes actual elevated skull actor for 0.5 after defense")
	actor.position = Vector2(300, 100)
	actor.is_invincible = false
	## 超距检查以第二发之前的生命为基线，独立于上一发伤害断言。
	var hp_before_far_blade: float = actor.current_hp
	_hazard(room, "blade", Vector2(60, 100), Vector2.RIGHT)
	for frame: int in range(80):
		await physics_frame
	_check(actor.current_hp == hp_before_far_blade, "180px blade cannot hit ally 240px away")
	var moving_source: CharacterBody2D = CharacterBody2D.new()
	moving_source.position = Vector2(200, 100)
	room.add_child(moving_source)
	var sweep: Node2D = _hazard(room, "sweep", moving_source.position, Vector2.RIGHT, {"warning_duration": 0.0, "full_circle": true, "follow_source": true, "radius": 48.0, "duration": 0.3})
	sweep.set("source", moving_source)
	moving_source.position = Vector2(250, 100)
	moving_source.velocity = Vector2(75, 0)
	await physics_frame
	await physics_frame
	_check(sweep.position.distance_to(moving_source.position) < 0.1, "rotating sweep follows actual moving charge source")
	_check(float(sweep.call("ai_danger_at", Vector2(230, 100), Vector2.ZERO, 0.1)) > 0.0, "full circle charge threatens rear sector")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.position = Vector2(110, 200)
	var shape: CollisionShape2D = CollisionShape2D.new()
	var box: RectangleShape2D = RectangleShape2D.new()
	box.size = Vector2(12, 100)
	shape.shape = box
	wall.add_child(shape)
	room.add_child(wall)
	var fire: Node2D = _hazard(room, "roaming_fire", Vector2(60, 200), Vector2.RIGHT, {"warning_duration": 0.0, "duration": 2.0})
	fire.set("_tracking_left", 2.0)
	for frame: int in range(50):
		await physics_frame
	_check(fire.position.x < 105.0 and (fire.get("direction") as Vector2).x < 0.0, "fire turns away at real wall without crossing")
	room.queue_free()
	await process_frame

## Real wall overlap must stop new attacks and terminate a blade whose width grows into rock.
func _initial_wall_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var wall: StaticBody2D = StaticBody2D.new()
	wall.position = Vector2(100, 100)
	wall.collision_layer = 1
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(30, 30)
	shape.shape = rectangle
	wall.add_child(shape)
	room.add_child(wall)
	await physics_frame
	var blade: Node2D = _hazard(room, "blade", wall.position, Vector2.RIGHT)
	var fire: Node2D = _hazard(room, "roaming_fire", wall.position, Vector2.RIGHT, {"warning_duration": 0.0, "duration": 1.0})
	_check(float(blade.call("_wall_fraction", wall.position, Vector2.RIGHT * 3.0, 5.0)) == 0.0, "real initial wall overlap reports blocked fraction")
	for frame: int in range(5):
		await physics_frame
	_check(not is_instance_valid(blade), "initially wall-overlapping blade disappears immediately")
	_check(fire.position.is_equal_approx(wall.position), "initially overlapping roaming fire does not tunnel out through rock")
	wall.queue_free()
	fire.queue_free()
	await process_frame
	var lateral_wall: StaticBody2D = StaticBody2D.new()
	lateral_wall.position = Vector2(200, 117)
	lateral_wall.collision_layer = 1
	var lateral_shape: CollisionShape2D = CollisionShape2D.new()
	var lateral_rectangle: RectangleShape2D = RectangleShape2D.new()
	lateral_rectangle.size = Vector2(600, 10)
	lateral_shape.shape = lateral_rectangle
	lateral_wall.add_child(lateral_shape)
	room.add_child(lateral_wall)
	await physics_frame
	var growing: Node2D = _hazard(room, "blade", Vector2(40, 100), Vector2.RIGHT)
	var last_travel: float = 0.0
	for frame: int in range(65):
		if is_instance_valid(growing):
			last_travel = float(growing.get("_travelled"))
		await physics_frame
	_check(not is_instance_valid(growing), "blade expanding sideways into actual wall disappears")
	_check(last_travel > 70.0 and last_travel < 120.0, "growing blade first travels through gap then stops as width reaches rock")
	room.queue_free()
	await process_frame

## Emitted effects finish on their own clocks even after their dead owner is released.
func _orphan_attack_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var owner: WaveActor = WaveActor.new()
	room.add_child(owner)
	var blade: Node2D = _hazard(room, "blade", Vector2(60, 100), Vector2.RIGHT)
	var fire: Node2D = _hazard(room, "roaming_fire", Vector2(60, 200), Vector2.RIGHT, {"warning_duration": 0.05, "duration": 1.0})
	var pillar: Node2D = _hazard(room, "pillar", Vector2(60, 300), Vector2.RIGHT, {"warning_duration": 0.1})
	for hazard: Node2D in [blade, fire, pillar]:
		hazard.set("source", owner)
	owner.is_dead = true
	for frame: int in range(3):
		await physics_frame
	_check(is_instance_valid(blade) and is_instance_valid(fire) and is_instance_valid(pillar), "owner death does not cancel emitted blade and fire warnings")
	owner.queue_free()
	await process_frame
	for frame: int in range(8):
		await physics_frame
	_check(is_instance_valid(blade) and blade.position.x > 80.0, "released owner sword energy continues real travel")
	_check(is_instance_valid(fire) and fire.position.x > 65.0, "released owner roaming fire continues real travel")
	_check(is_instance_valid(pillar) and bool(pillar.get("_fired")), "released owner pillar warning still activates")
	_check(float(blade.call("ai_danger_at", blade.position + Vector2(10, 0), Vector2.ZERO, 0.3)) > 0.0, "orphan sword energy still provides danger prediction")
	for frame: int in range(75):
		await physics_frame
	_check(not is_instance_valid(blade) and not is_instance_valid(fire) and not is_instance_valid(pillar), "orphan attacks expire normally without resource leaks")
	room.queue_free()
	await process_frame

## Tall roaming fire hurts its ground disk only; the lunar projectile remains a filled shape.
func _visual_footprint_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var base: WaveActor = WaveActor.new()
	base.position = Vector2(100, 100)
	room.add_child(base)
	base.add_to_group(&"player")
	var above: WaveActor = WaveActor.new()
	above.position = Vector2(100, -50)
	room.add_child(above)
	above.add_to_group(&"player")
	var fire: Node2D = _hazard(room, "roaming_fire", base.position, Vector2.RIGHT, {"warning_duration": 0.0, "speed": 0.0})
	fire.set_physics_process(false)
	fire.call("_physics_process", 0.05)
	_check(base.current_hp == 4.0, "tall fire damages actual bottom disk")
	_check(above.current_hp == 5.0, "tall visible upper body cannot damage actors")
	_check(float(fire.call("ai_danger_at", above.position, Vector2.ZERO, 0.1)) == 0.0, "tall visible body does not enlarge AI footprint")
	var blade: Node2D = _hazard(room, "blade", Vector2(300, 100), Vector2.RIGHT)
	blade.set_physics_process(false)
	var crescent: PackedVector2Array = blade.call("_crescent_points", 18.0, 0.85, 0.35) as PackedVector2Array
	_check(Geometry2D.triangulate_polygon(crescent).size() > 0, "lunar silhouette is a valid filled polygon")
	room.queue_free()
	await process_frame

## The smaller pillar still hits inner actors while leaving its former outer annulus safe.
func _reduced_pillar_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var inner: WaveActor = WaveActor.new()
	inner.position = Vector2(112, 100)
	room.add_child(inner)
	inner.add_to_group(&"player")
	var outer: WaveActor = WaveActor.new()
	outer.position = Vector2(116, 100)
	room.add_child(outer)
	outer.add_to_group(&"player")
	var pillar: Node2D = _hazard(room, "pillar", Vector2(100, 100), Vector2.RIGHT)
	pillar.set_physics_process(false)
	pillar.call("_physics_process", 0.81)
	_check(inner.current_hp == 4.5, "reduced pillar damages inner12px footprint")
	_check(outer.current_hp == 5.0, "reduced pillar leaves former16px annulus safe")
	var lock: Node2D = _hazard(room, "platform_lock", Vector2(100, 100), Vector2.ZERO, {"warning_duration": 0.0, "duration": 2.0})
	lock.set_physics_process(false)
	lock.call("_physics_process", 0.2)
	_check(outer.current_hp == 5.0 and inner.current_hp == 4.5, "demon eyes are visual only")
	_check(float(lock.call("ai_danger_at", inner.position, Vector2.ZERO, 0.5)) == 0.0, "demon eye markers are not fake AI hazards")
	room.queue_free()
	await process_frame
