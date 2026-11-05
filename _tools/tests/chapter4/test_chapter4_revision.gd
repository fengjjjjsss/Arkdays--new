## ===== Chapter-four revised collision, health, occupation and wreck regression =====
## Run Godot --headless --path . --script res://_tools/tests/chapter4/test_chapter4_revision.gd.
extends SceneTree

var _checks: int = 0 ## Assertions executed on production actors and physics.
var _failures: int = 0 ## Any failure returns a failing process status.
var _state: Node = null ## Resolve autoload only after SceneTree bootstrap.
var _catalog: Script = null ## Runtime loading avoids autoload compile ordering.

## Begin after the engine installs project autoloads.
func _initialize() -> void:
	_run.call_deferred()

## Report exact failures while continuing independent fixtures.
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CHAPTER4_REVISION_FAIL: " + label)

## Create a real SceneTree room; source-death effects belong to current_scene.
func _room() -> Node2D:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	return room

## Construct a production actor with detached config and stop autonomous attacks.
func _actor(room: Node2D, id: String, team: String, point: Vector2, defense: float = -1.0, hp: int = -1) -> Node2D:
	var config: Resource = _catalog.call("actor_config", id).duplicate() as Resource
	config.set("pickup_drop_chance", 0.0)
	if defense >= 0.0:
		config.set("defense", defense)
		config.set("magic_resistance", 0.0)
	if hp > 0:
		config.set("max_hp", hp)
	var actor: Node2D = (load("res://resources/enemies/common/chapter4_actor.gd") as Script).new() as Node2D
	actor.call("configure", config, team, null, Vector2.ZERO)
	actor.position = point
	room.add_child(actor)
	actor.set_physics_process(false)
	(actor.get("weapon") as Node).set_physics_process(false)
	return actor

## Release every node before the next physics fixture; no leaked transient actors.
func _release(room: Node) -> void:
	current_scene = null
	room.queue_free()
	await process_frame
	await process_frame

## Instantiate the production circle-swept projectile but step it deterministically.
func _bullet(room: Node2D, point: Vector2, team: String, damage: float = 1.0) -> Node2D:
	var bullet: Node2D = (load("res://scene/chapter4/chapter4_projectile.gd") as Script).new() as Node2D
	bullet.set("hit_radius", 3.0)
	bullet.set("attacker_team", team)
	bullet.set("speed", 200.0)
	bullet.call("setup", Vector2.RIGHT, damage)
	bullet.position = point
	room.add_child(bullet)
	bullet.set_physics_process(false)
	return bullet

## Put an actual wall collision body across the projectile or blast route.
func _wall(room: Node2D, point: Vector2) -> StaticBody2D:
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = point
	var collider: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(6, 40)
	collider.shape = rectangle
	wall.add_child(collider)
	room.add_child(wall)
	return wall

## Run finite fixtures and require each category to reach its production assertions.
func _run() -> void:
	_state = root.get_node("GameState")
	_state.call("reset_run")
	_catalog = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	await _test_grazing(false, false)
	await _test_grazing(true, false)
	await _test_grazing(false, true)
	await _test_health_and_elite()
	await _test_caster_spell()
	await _test_gates()
	await _test_wreck("helicopter")
	await _test_wreck("armored_car")
	await create_timer(1.8).timeout
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	OS.delay_msec(200) ## Let the mixer release test-only crash and hit streams.
	await create_timer(0.1).timeout
	_check(_checks >= 45, "all finite revision fixtures reached assertions")
	print("CHAPTER4_REVISION_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)

## A center ray misses at seven pixels; combined radii still hit unless a wall intervenes.
func _test_grazing(with_wall: bool, with_ally: bool) -> void:
	var room: Node2D = _room()
	var victim: Node2D = _actor(room, "support_placeholder", "support", Vector2(150, 107))
	var ally: Node2D = null
	if with_ally:
		ally = _actor(room, "rhodes_melee", "enemy", Vector2(120, 100))
	if with_wall:
		_wall(room, Vector2(125, 100))
	var bullet: Node2D = _bullet(room, Vector2(100, 100), "enemy")
	await physics_frame
	await physics_frame
	var collider: CollisionShape2D = victim.get_node("CollisionShape2D") as CollisionShape2D
	_check((collider.shape as CircleShape2D).radius < 7.0 and (collider.shape as CircleShape2D).radius + float(bullet.get("hit_radius")) * float(bullet.get("size_multiplier")) > 7.0, "grazing fixture misses center ray but intersects swept circle")
	var hp_before: float = float(victim.get("current_hp"))
	var ally_hp: float = float(ally.get("current_hp")) if ally != null else 0.0
	bullet.call("_physics_process", 0.5)
	_check(is_equal_approx(float(victim.get("current_hp")), hp_before if with_wall else hp_before - 1.0), "real wall blocks grazing shot" if with_wall else "real grazing shot causes exactly one hit")
	if ally != null:
		_check(is_equal_approx(float(ally.get("current_hp")), ally_hp), "same-faction actor remains undamaged and transparent")
	await _release(room)

## Support keeps half-point life through repeated hits; elites retain base defense semantics.
func _test_health_and_elite() -> void:
	var room: Node2D = _room()
	var support: Node2D = _actor(room, "support_placeholder", "support", Vector2(100, 100))
	_check(is_equal_approx(float(support.get("current_hp")), 4.6), "support actual starting HP is exactly4.6 (9 x0.5 x0.8 +1)")
	support.call("take_unit_damage", 100.0, &"direct", "support")
	_check(is_equal_approx(float(support.get("current_hp")), 4.6), "friendly damage preserves support health")
	for hit: float in [1.0, 1.5, 1.6]:
		support.call("take_unit_damage", hit, &"direct", "enemy")
	_check(is_equal_approx(float(support.get("current_hp")), 0.5) and not bool(support.get("is_dead")), "multiple wounds retain living half-point health")
	support.call("take_unit_damage", 0.5, &"direct", "enemy")
	_check(float(support.get("current_hp")) == 0.0 and bool(support.get("is_dead")), "final half-point wound kills once")
	var ordinary: Node2D = _actor(room, "rhodes_melee", "enemy", Vector2(200, 100))
	var elite: Node2D = _actor(room, "rhodes_elite", "enemy", Vector2(260, 100))
	var base_data: Resource = ordinary.get("actor_data") as Resource
	var elite_data: Resource = elite.get("actor_data") as Resource
	_check(float(ordinary.get("current_hp")) == 14.0 and float(elite.get("current_hp")) == 18.0, "derived elite actual HP is round14x1.25=18")
	_check(is_equal_approx(float(elite_data.get("attack_damage")), 2.5) and is_equal_approx(float(elite_data.get("defense")), 1.5), "derived elite attack2.5 defense1.5")
	_check(elite_data.get("enemy_frames") == base_data.get("enemy_frames") and str(elite_data.get("actor_id")) == "rhodes_melee", "elite retains actual ordinary melee source configuration")
	var base_sprite: AnimatedSprite2D = ordinary.get_node("AnimatedSprite2D") as AnimatedSprite2D
	var elite_sprite: AnimatedSprite2D = elite.get_node("AnimatedSprite2D") as AnimatedSprite2D
	_check(elite_sprite.modulate.r > elite_sprite.modulate.g and elite_sprite.modulate.r > elite_sprite.modulate.b, "actual elite sprite visibly red")
	_check(is_equal_approx(elite_sprite.scale.x / base_sprite.scale.x, 1.1) and is_equal_approx(elite_sprite.scale.y / base_sprite.scale.y, 1.1), "actual elite displayed scale is ordinaryx1.1")
	ordinary.call("take_unit_damage", 3.0, &"direct", "support")
	elite.call("take_unit_damage", 3.0, &"direct", "support")
	_check(is_equal_approx(float(ordinary.get("current_hp")), 12.0) and is_equal_approx(float(elite.get("current_hp")), 16.5), "ordinary and elite physical damage retain shared defense subtraction")
	## 跨两层检查派生精英与独立虫类：倍率只算一次，且零攻击不被抬高。
	var expected: Dictionary = {
		"rhodes_melee_elite": [2.5, 2.5], "rhodes_defender_elite": [1.5, 2.5],
		"rhodes_sniper_elite": [2.0, 2.5], "rhodes_caster_elite": [2.0, 2.5],
		"c5_armored_car_elite": [1.5, 3.0], "c5_helicopter_elite": [1.5, 2.5],
		"c5_rhodes_defender_elite": [1.5, 2.5], "c5_hound_elite": [1.0, 2.0],
		"c5_shelled_elite": [1.0, 2.0], "c5_bomber_elite": [0.0, 2.0],
		"yaoguai_elite": [0.0, 2.5]
	}
	for id: String in expected:
		var data: Resource = _catalog.call("actor_config", id) as Resource
		_check(is_equal_approx(float(data.get("attack_damage")), float(expected[id][0])) and is_equal_approx(float(data.get("shell_damage")), float(expected[id][1])), id + " rounds attacks upward to half points once")
		var again: Resource = _catalog.call("actor_config", id) as Resource
		_check(is_equal_approx(float(again.get("attack_damage")), float(data.get("attack_damage"))), id + " repeated lookup does not compound elite damage")
	_check(is_equal_approx(float(base_data.get("attack_damage")), 2.0), "elite rounding preserves shared ordinary melee config")
	await _release(room)

## Use the caster's production emission so the projectile itself proves spell typing.
func _test_caster_spell() -> void:
	var room: Node2D = _room()
	var caster: Node2D = _actor(room, "rhodes_caster", "enemy", Vector2(100, 100))
	var victim: Node2D = _actor(room, "support_placeholder", "support", Vector2(150, 100), 99.0, 100)
	var weapon: Node = caster.get("weapon") as Node
	weapon.call("_emit_bullet", Vector2.RIGHT)
	var bullet: Node2D = null
	for child: Node in room.get_children():
		if child.get_script() == load("res://scene/chapter4/chapter4_projectile.gd"):
			bullet = child as Node2D
			break
	_check(bullet != null, "actual caster creates projectile")
	if bullet != null:
		bullet.set_physics_process(false)
		victim.global_position = bullet.global_position + Vector2(50, 0)
		await physics_frame
		await physics_frame
		var before: float = float(victim.get("current_hp"))
		var damage: float = float((caster.get("actor_data") as Resource).get("attack_damage"))
		_check(bullet.get("damage_kind") == &"spell", "caster emitted projectile actually carries spell kind")
		bullet.call("_physics_process", 0.5)
		_check(is_equal_approx(float(victim.get("current_hp")), before - damage), "caster spell ignores actual physical defense99")
		var data: Resource = caster.get("actor_data") as Resource
		_check(is_equal_approx(float(data.get("attack_release_advance")), 0.035), "caster final-frame advancement remains0.035sec")
	await _release(room)

## Two real battle doors show ordinary10, last15, and reset to10 after a gate is retaken.
func _test_gates() -> void:
	var room: Node2D = _room()
	var battle: Node = (load("res://scene/chapter4/chapter4_battle.gd") as Script).new() as Node
	room.add_child(battle)
	battle.set("_room", room)
	battle.set_process(false)
	var door_script: Script = load("res://scene/chapter4/chapter4_door.gd") as Script
	var first: Node2D = door_script.new() as Node2D
	var last: Node2D = door_script.new() as Node2D
	first.set("gate_id", "Blue0")
	last.set("gate_id", "Blue1")
	room.add_child(first)
	room.add_child(last)
	(battle.get("doors") as Array).append(first)
	(battle.get("doors") as Array).append(last)
	battle.call("_refresh_capture_requirements")
	_check(int(first.get("capture_required")) == 10 and int(last.get("capture_required")) == 10, "actual ordinary gate requirement10")
	for index: int in range(9):
		first.call("accept_support", 1000 + index)
	_check(not bool(first.get("captured")), "nine soldiers cannot capture ordinary gate")
	first.call("accept_support", 1009)
	_check(bool(first.get("captured")), "tenth soldier captures ordinary gate")
	battle.call("_refresh_capture_requirements")
	_check(int(last.get("capture_required")) == 15, "actual last uncaptured gate requirement15")
	for index: int in range(14):
		last.call("accept_support", 2000 + index)
	_check(not bool(last.get("captured")), "fourteen soldiers cannot capture last gate")
	first.call("advance_recapture", 10.0, true, false)
	battle.call("_refresh_capture_requirements")
	_check(not bool(first.get("captured")) and int(first.get("capture_required")) == 10 and int(last.get("capture_required")) == 10, "retaken gate restores ordinary10 when two gates remain")
	_check(int(first.get("support_progress")) == 0, "retaken gate resets entered soldier progress")
	await _release(room)

## Real vehicle death creates a scene-owned wreck; crash damage is finite and clear waits.
func _test_wreck(kind: String) -> void:
	var room: Node2D = _room()
	var target: Node2D = _actor(room, "support_placeholder", "support", Vector2(130, 100), 0.0, 100)
	var source: Node2D = _actor(room, kind, "enemy", Vector2(100, 100))
	var battle: Node = (load("res://scene/chapter4/chapter4_battle.gd") as Script).new() as Node
	room.add_child(battle)
	battle.set("_room", room)
	battle.set_process(false)
	battle.set("_current_wave_index", 0)
	battle.set("_gap_left", 0.0)
	var hp_before: float = float(target.get("current_hp"))
	source.call("take_unit_damage", 10000.0, &"direct", "support")
	source.call("_die")
	var wrecks: Array[Node] = get_nodes_in_group(&"chapter4_vehicle_wreck")
	_check(wrecks.size() == 1 and bool(source.get("is_dead")), kind + " real death creates exactly one wreck")
	if wrecks.size() == 1:
		var wreck: Node = wrecks[0]
		wreck.set_process(false)
		_check(wreck.get_parent() == current_scene, kind + " wreck belongs to actual current scene")
		battle.call("step", 0.0)
		_check(not bool(battle.get("completed")), kind + " battle clear waits for outstanding wreck")
		wreck.call("_process", 0.79 if kind == "helicopter" else 0.34)
		_check(is_equal_approx(float(target.get("current_hp")), hp_before), kind + " death has no premature damage")
		await physics_frame
		wreck.call("_process", 0.02)
		var expected: float = hp_before - 3.0 if kind == "helicopter" else hp_before
		_check(is_equal_approx(float(target.get("current_hp")), expected), kind + " crash damage3 only for helicopter")
		_check(bool(wreck.get("exploded")) and is_equal_approx(float(wreck.get("crash_radius")), 48.0), kind + " wreck explosion one-shot lock and radius48")
		wreck.call("_process", 0.3)
		_check(is_equal_approx(float(target.get("current_hp")), expected), kind + " crash never damages twice")
		_check(get_nodes_in_group(&"chapter4_vehicle_wreck").size() == 1, kind + " repeated death creates no extra wreck")
		battle.call("step", 0.0)
		_check(not bool(battle.get("completed")), kind + " clear waits until wreck actually leaves scene")
		wreck.call("_process", 1.0)
		_check(wreck.is_queued_for_deletion(), kind + " finite wreck clock releases its own node")
		await process_frame
		battle.call("step", 0.0)
		_check(bool(battle.get("completed")) and str(battle.get("completion_reason")) == "clear", kind + " clear allowed after last wreck disappears")
	await _release(room)
