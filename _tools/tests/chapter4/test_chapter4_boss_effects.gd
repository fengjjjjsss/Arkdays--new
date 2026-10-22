## ===== Real shape contacts and source cancellation for boss summons =====
extends SceneTree

const EFFECT: Script = preload("res://scene/chapter4/chapter4_boss_effect.gd")
var _checks: int = 0 ## Keep failed assertions visible in the process exit code.
var _failures: int = 0 ## Report every independent regression.

class ProbeSource:
	extends Node2D
	var is_dead: bool = false
	var current_hp: float = 100.0
	var boss_role: String = "chen"

class ProbeController:
	extends Node
	var bonus: float = 0.0
	## Match the live controller's damage aura API.
	func boss_damage_bonus(_source: Node) -> float:
		return bonus

class ProbeTarget:
	extends CharacterBody2D
	var current_hp: float = 100.0
	var is_downed: bool = false
	var is_dead: bool = false
	var defense: float = 0.0
	var resistance: float = 0.0
	var hits: int = 0
	var last_kind: StringName = &""
	var last_raw: float = 0.0
	## Expose the same physical defense query as player and support.
	func get_defense() -> float:
		return defense
	## Expose the same magic resistance query as player and support.
	func get_magic_resistance() -> float:
		return resistance
	## Production health APIs receive raw damage and mitigate exactly once.
	func take_damage(amount: float, damage_kind: StringName) -> void:
		hits += 1
		last_kind = damage_kind
		last_raw = amount
		current_hp -= CombatRules.damage_after_magic_resistance(amount,resistance) if damage_kind == &"spell" else CombatRules.damage_after_defense(amount,defense)
	## Supports additionally reject friendly faction damage.
	func take_unit_damage(amount: float, damage_kind: StringName, attacker_team: String) -> void:
		if attacker_team == "enemy":
			take_damage(amount,damage_kind)

## Begin after the scene tree and autoloads have initialized.
func _initialize() -> void:
	_run.call_deferred()

## Continue after failures and preserve a meaningful exit code.
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("BOSS_EFFECT_FAIL " + label)

## Construct a genuine registered physics body with a small offsettable footprint.
func _target(room: Node2D, point: Vector2, group: String) -> ProbeTarget:
	var target: ProbeTarget = ProbeTarget.new()
	target.position = point
	target.collision_layer = 2 if group == "player" else 4
	target.collision_mask = 0
	var shape: CollisionShape2D = CollisionShape2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 6.0
	shape.shape = circle
	target.add_child(shape)
	room.add_child(target)
	target.add_to_group(group)
	return target

## Hold automatic stepping so all contact and time assertions are deterministic.
func _effect(room: Node2D, controller: ProbeController, source: ProbeSource, kind: String) -> Node2D:
	var effect: Node2D = EFFECT.new() as Node2D
	room.add_child(effect)
	effect.call("setup",controller,source,kind)
	effect.set_physics_process(false)
	effect.set("dragon_speed",0.0)
	return effect

## Exercise both target APIs, geometry, cooldowns, wall rejection and teardown.
func _run() -> void:
	var speed_probe: Node2D = EFFECT.new() as Node2D
	_check(is_equal_approx(speed_probe.get("shield_spin"), 54.0), "shield animation accelerates another50 percent from36fps")
	_check(is_equal_approx(speed_probe.get("orbit_speed"), 3.0) and is_equal_approx(speed_probe.get("hit_cooldown"), 0.8), "animation acceleration preserves orbit and damage cooldown")
	speed_probe.free()
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var controller: ProbeController = ProbeController.new()
	room.add_child(controller)
	var source: ProbeSource = ProbeSource.new()
	source.position = Vector2(576,400)
	room.add_child(source)
	var dragon: Node2D = _effect(room,controller,source,"dragon")
	var player: ProbeTarget = _target(room,dragon.global_position,"player")
	var support: ProbeTarget = _target(room,dragon.global_position + Vector2(8,0),"chapter4_support")
	var enemy: ProbeTarget = _target(room,dragon.global_position,"enemy")
	var far: ProbeTarget = _target(room,dragon.global_position + Vector2(80,0),"player")
	var downed: ProbeTarget = _target(room,dragon.global_position,"player")
	downed.is_downed = true
	player.defense = 2.0
	player.resistance = 0.0
	support.defense = 0.0
	support.resistance = 2.0
	await physics_frame
	await physics_frame
	dragon.call("step",0.0)
	_check(player.hits == 1 and player.last_kind == &"spell" and is_equal_approx(player.current_hp,97.0),"dragon chooses magic weakpoint and mitigates once")
	_check(support.hits == 1 and support.last_kind == &"direct" and is_equal_approx(support.current_hp,97.0),"dragon chooses physical weakpoint for support")
	_check(enemy.hits == 0,"enemy bodies never receive friendly fire")
	_check(far.hits == 0,"central field is not a damaging area")
	_check(downed.hits == 0,"downed bodies ignored")
	dragon.call("step",0.79)
	_check(player.hits == 1 and support.hits == 1,"contact cannot repeat before0.8 seconds")
	dragon.call("step",0.01)
	_check(player.hits == 2 and support.hits == 2,"independent contacts resume at0.8 seconds")
	_check(bool(dragon.call("belongs_to",source)),"source identity supports controller cleanup")
	source.is_dead = true
	dragon.call("step",0.0)
	_check(not bool(dragon.get("active")) and player.hits == 2,"dead source stops contact immediately")
	await process_frame
	source.is_dead = false
	var shield: Node2D = _effect(room,controller,source,"shield")
	controller.bonus = 1.0
	player.position = shield.global_position
	await physics_frame
	await physics_frame
	shield.call("step",0.0)
	_check(player.last_kind == &"direct" and player.last_raw == 4.0,"shield is physical and adds live controller aura")
	var start_angle: float = float(shield.get("_orbit_angle"))
	shield.call("_move_effect",0.3)
	shield.set("age",0.3)
	shield.call("_move_effect",0.01)
	_check(is_equal_approx(shield.global_position.distance_to(source.global_position),60.0),"shield reaches60px radius after brief outward throw")
	_check(float(shield.get("_orbit_angle")) < start_angle,"shield orbit is counterclockwise")
	source.position += Vector2(40,30)
	shield.call("_move_effect",0.01)
	_check(is_equal_approx(shield.global_position.distance_to(source.global_position),60.0),"shield tracks live caster movement")
	shield.call("step",10.0)
	_check(not bool(shield.get("active")),"shield expires at10 seconds")
	await process_frame
	var bounded: Node2D = _effect(room,controller,source,"dragon")
	bounded.set("dragon_speed",100.0)
	for index: int in range(500):
		bounded.call("_move_effect",0.05)
		var point: Vector2 = bounded.global_position
		_check(Rect2(0,0,1152,800).grow(-21.0).has_point(point),"dragon remains inside full room bounds")
	bounded.call("step",10.0)
	_check(not bool(bounded.get("active")),"dragon expires at10 seconds")
	await process_frame
	source.position = Vector2(576,400)
	var blocked: Node2D = _effect(room,controller,source,"dragon")
	player.position = blocked.global_position + Vector2(18,0)
	var wall: StaticBody2D = StaticBody2D.new()
	wall.position = blocked.global_position + Vector2(9,0)
	wall.collision_layer = 1
	var wall_shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(2,40)
	wall_shape.shape = rectangle
	wall.add_child(wall_shape)
	room.add_child(wall)
	await physics_frame
	await physics_frame
	var before: int = player.hits
	blocked.call("step",0.0)
	_check(player.hits == before,"actual nearby overlapping body across wall is protected")
	source.free()
	blocked.call("step",0.0)
	_check(not bool(blocked.get("active")),"freed source cancels safely through WeakRef")
	room.queue_free()
	await process_frame
	print("BOSS_EFFECT_CHECKS ",_checks," failures=",_failures)
	quit(0 if _failures == 0 else 1)
