## ===== Projectile travel, faction, cover, volley and foot collision regressions =====
extends SceneTree

var failures: int = 0

## Run after autoload initialization.
func _initialize() -> void:
	_run.call_deferred()

## Collect failures without aborting cleanup.
func _expect(value: bool, label: String) -> void:
	if not value:
		failures += 1
		push_error(label)

## Build stationary live actors using production configurations.
func _actor(room: Node2D, id: String, team: String, point: Vector2) -> Node2D:
	var actor: Variant = load("res://resources/enemies/common/chapter4_actor.gd").new()
	var data: Chapter4ActorConfig = load("res://resources/enemies/common/chapter4_%s.tres" % id).duplicate() as Chapter4ActorConfig
	actor.call("configure", data, team, null, Vector2.ZERO)
	room.add_child(actor)
	actor.position = point
	actor.set_physics_process(false)
	return actor

## Real physics checks: delayed damage, ally pass-through, walls and reflection compatibility.
func _run() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var shooter: Variant = _actor(room, "rhodes_sniper", "enemy", Vector2(0, 40))
	var ally: Variant = _actor(room, "police_melee", "enemy", Vector2(40, 40))
	var target: Variant = _actor(room, "support_placeholder", "support", Vector2(80, 40))
	var hp: float = target.current_hp
	var ally_hp: float = ally.current_hp
	await physics_frame
	shooter.call("perform_attack", target)
	_expect(target.current_hp == hp, "ranged damage must wait for impact")
	await create_timer(1.2).timeout
	_expect(target.current_hp < hp, "flight damages support on impact")
	_expect(ally.current_hp == ally_hp, "friendly body does not intercept or take damage")
	var wall: StaticBody2D = StaticBody2D.new()
	var collider: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = Vector2(4, 24)
	collider.shape = shape
	wall.add_child(collider)
	room.add_child(wall)
	wall.position = Vector2(50, 40)
	await physics_frame
	hp = target.current_hp
	var bullet: Variant = load("res://scene/chapter4/chapter4_projectile.gd").new()
	bullet.speed = 200
	bullet.setup(Vector2.RIGHT, 3)
	room.add_child(bullet)
	bullet.position = Vector2(10, 40)
	await create_timer(0.5).timeout
	_expect(target.current_hp == hp, "wall blocks projectile damage")
	wall.queue_free()
	await physics_frame
	bullet = load("res://scene/chapter4/chapter4_projectile.gd").new()
	bullet.setup(Vector2.RIGHT, 3)
	room.add_child(bullet)
	bullet.position = Vector2(10, 40)
	bullet.reflect_setup(null, 3, false)
	bullet.call("_on_body_entered", target)
	_expect(target.current_hp == hp and not bullet.is_queued_for_deletion(), "reflected shot ignores supports")
	bullet.call("_on_body_entered", ally)
	_expect(ally.current_hp < ally_hp, "reflected shot damages hostile")
	for role: String in ["w", "kingslayer", "skullshatterer"]:
		var actor: Variant = load("res://scene/player.tscn").instantiate()
		actor.set_script(load("res://scene/actors/skull_actor.gd" if role == "skullshatterer" else "res://scene/actors/squad_actor.gd"))
		actor.set("role_id", role)
		room.add_child(actor)
		actor.set_physics_process(false)
		var collision: CollisionShape2D = actor.get_node("CollisionShape2D") as CollisionShape2D
		_expect(collision.position.y == (0.0 if role == "skullshatterer" else 5.0 if role == "kingslayer" else 6.0), role + " foot collision offset")
	var player: Variant = load("res://scene/player.tscn").instantiate()
	room.add_child(player)
	player.position = Vector2(80, 40)
	player.set_physics_process(false)
	var player_hp: float = player.current_hp
	shooter.call("perform_attack", player)
	_expect(player.current_hp == player_hp, "player damage waits for travel")
	await create_timer(1.2).timeout
	_expect(player.current_hp < player_hp, "shot aims at the shifted player collision center")
	room.queue_free()
	await process_frame
	await process_frame
	print("CHAPTER4_PROJECTILES checks=travel,faction,wall,reflection,3foot_colliders failures=", failures)
	quit(1 if failures > 0 else 0)