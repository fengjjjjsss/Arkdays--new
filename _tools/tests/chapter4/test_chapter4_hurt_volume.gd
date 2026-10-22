## ===== Actual physics regression for fitted chapter-four hurt volumes =====
extends SceneTree
var _checks: int = 0
var _failed: int = 0
var _body_overlaps: int = 0 ## Real Area/body callbacks observed by reflected flight fixtures.

## Resolve production scripts after project autoload bootstrap.
func _initialize() -> void:
	_run.call_deferred()

## Count independently verified conditions.
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failed += 1
		push_error("HURT_VOLUME_FAIL: " + label)

## Exercise the exact production player ray and support disk sweeps at visual body edges.
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	for id: String in ["chen", "hoshiguma", "heisuo", "helicopter", "armored_car"]:
		var room: Node2D = Node2D.new()
		root.add_child(room)
		current_scene = room
		var actor: Node2D = null
		if id in ["chen", "hoshiguma", "heisuo"]:
			var paths: Script = load("res://scene/combat/enemy_paths.gd") as Script
			actor = (load(paths.call("scene_path", "enemy_" + id)) as PackedScene).instantiate() as Node2D
			var config: Resource = (actor.get("config") as Resource).duplicate() as Resource
			config.set("pickup_drop_chance", 0.0)
			actor.set("config", config)
		else:
			actor = (load("res://resources/enemies/common/chapter4_actor.gd") as Script).new() as Node2D
			actor.call("configure", catalog.call("actor_config", id), "enemy", null, Vector2.ZERO)
		actor.position = Vector2(200, 150)
		room.add_child(actor)
		actor.set_physics_process(false)
		if id in ["chen", "hoshiguma"]:
			actor.set("active", true)
		elif id == "heisuo":
			actor.set("action", &"idle")
		var weapon: Node = actor.get_node_or_null("Chapter4Weapon")
		if actor.get("weapon") is Node:
			weapon = actor.get("weapon") as Node
		if weapon != null:
			weapon.set_physics_process(false)
		await physics_frame
		await physics_frame
		var foot: CollisionShape2D = actor.get_node("CollisionShape2D") as CollisionShape2D
		var hurt: CollisionShape2D = actor.get_node("ToachDamageArea/CollisionShape2D") as CollisionShape2D
		_check(foot.shape is CircleShape2D and (foot.shape as CircleShape2D).radius <= 6.0, id + " navigation feet remain small")
		_check(hurt.shape is RectangleShape2D, id + " visual hurt volume activated")
		if not hurt.shape is RectangleShape2D:
			room.queue_free()
			await process_frame
			continue
		var half: Vector2 = (hurt.shape as RectangleShape2D).size * 0.5
		var center: Vector2 = hurt.global_position
		_check(half.y > 12.0 and half.x > 10.0, id + " fitted shape larger than old feet circle")
		var y: float = center.y - half.y + 1.0
		for outside: bool in [false, true]:
			var player_bullet: Node2D = (load("res://scene/bullet.tscn") as PackedScene).instantiate() as Node2D
			room.add_child(player_bullet)
			player_bullet.set_physics_process(false)
			var shot_y: float = center.y - half.y - 5.0 if outside else y
			var hp: float = float(actor.get("current_hp"))
			player_bullet.call("_sweep_segment", Vector2(center.x - half.x - 30, shot_y), Vector2(center.x + half.x + 30, shot_y))
			_check((float(actor.get("current_hp")) == hp) if outside else (float(actor.get("current_hp")) < hp), id + " actual player ray " + ("outside misses" if outside else "upper body hits"))
			if is_instance_valid(player_bullet) and not player_bullet.is_queued_for_deletion():
				player_bullet.queue_free()
			var support_bullet: Node2D = (load("res://scene/chapter4/chapter4_projectile.gd") as Script).new() as Node2D
			support_bullet.set("attacker_team", "support")
			support_bullet.set("speed", 200.0)
			support_bullet.call("setup", Vector2.RIGHT, 3.0)
			support_bullet.position = Vector2(center.x - half.x - 30.0, shot_y)
			room.add_child(support_bullet)
			support_bullet.set_physics_process(false)
			hp = float(actor.get("current_hp"))
			support_bullet.call("_physics_process", (half.x * 2.0 + 60.0) / 200.0)
			_check((float(actor.get("current_hp")) == hp) if outside else (float(actor.get("current_hp")) < hp), id + " actual support disk " + ("outside misses" if outside else "upper body hits"))
			await process_frame
		_check(float(actor.call("damage_segment_fraction", center + Vector2(-half.x - 10, -half.y - 1), center + Vector2(half.x + 10, -half.y - 1), 1.5)) < 1.0, id + " radius grazing hits upper edge")
		_check(is_inf(float(actor.call("damage_segment_fraction", center + Vector2(-half.x - 10, -half.y - 3), center + Vector2(half.x + 10, -half.y - 3), 1.5))), id + " beyond radius misses upper edge")
		var below: Node2D = (load("res://scene/chapter4/chapter4_projectile.gd") as Script).new() as Node2D
		below.set("attacker_team", "support")
		below.set("speed", 200.0)
		below.set("hit_radius", 1.0)
		below.call("setup", Vector2.RIGHT, 3.0)
		below.position = Vector2(center.x - half.x - 30, center.y + half.y + 3)
		room.add_child(below)
		below.set_physics_process(false)
		var below_hp: float = float(actor.get("current_hp"))
		below.call("_physics_process", (half.x * 2.0 + 60) / 200.0)
		_check(float(actor.get("current_hp")) == below_hp, id + " outside lower visual edge ignores navigation circle")
		await process_frame
		await _reflected_flight(room, actor, center, half, id, true)
		await _reflected_flight(room, actor, center, half, id, false)
		if id == "helicopter":
			var sprite: AnimatedSprite2D = actor.get_node("AnimatedSprite2D") as AnimatedSprite2D
			sprite.flip_h = true
			actor.call("_sync_damage_volume")
			_check(hurt.global_position.x < actor.global_position.x, "helicopter asymmetric body follows mirroring")
		current_scene = null
		room.queue_free()
		await process_frame
		await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	OS.delay_msec(200)
	await create_timer(0.1).timeout
	print("HURT_VOLUME_%s checks=%d failures=%d" % ["PASS" if _failed == 0 else "FAIL", _checks, _failed])
	quit(0 if _failed == 0 else 1)

## A real body_entered callback proves the reflected round overlaps physical feet.
func _on_reflected_overlap(_body: Node2D) -> void:
	_body_overlaps += 1

## Run normal 60 Hz projectile physics rather than a manual long-segment call.
func _reflected_flight(room: Node2D, actor: Node2D, center: Vector2, half: Vector2, id: String, below: bool) -> void:
	var bullet: Node2D = (load("res://scene/chapter4/chapter4_projectile.gd") as Script).new() as Node2D
	bullet.set("speed", 120.0)
	bullet.set("max_lifetime", 4.0)
	bullet.set("hit_radius", 1.0)
	bullet.call("setup", Vector2.RIGHT, 3.0)
	bullet.position = Vector2(center.x - half.x - 20, center.y + half.y + 3 if below else center.y - half.y + 1)
	room.add_child(bullet)
	bullet.call("reflect_setup", null, 3.0, false)
	bullet.connect("body_entered", _on_reflected_overlap)
	var hp: float = float(actor.get("current_hp"))
	_body_overlaps = 0
	var steps: int = ceili((half.x * 2.0 + 45.0) / 120.0 * 60.0) + 4
	for step: int in range(steps):
		await physics_frame
	await process_frame
	_check(float(actor.get("current_hp")) == hp if below else float(actor.get("current_hp")) < hp, id + " actual reflected 60 Hz " + ("below body misses" if below else "upper body hits"))
	if below:
		_check(_body_overlaps > 0, id + " reflected mask4 generated real feet body callback")
	if is_instance_valid(bullet) and not bullet.is_queued_for_deletion():
		bullet.queue_free()
	await process_frame
