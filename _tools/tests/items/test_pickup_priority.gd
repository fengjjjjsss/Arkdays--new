## ===== Physical pickup contact must precede remote platform collection =====
extends "res://_tools/tests/support/test_harness.gd"
var bullets: int = 0
## Start after global state initialization.
func _initialize() -> void:
	_run.call_deferred()
## Keep failures explicit while exercising all pickup-order cases.
## Count actual bullet instantiation rather than treating a buff flag as firing.
func _child_entered(node: Node) -> void:
	var script: Script = node.get_script() as Script
	if script != null and script.resource_path == "res://scene/combat/bullet.gd":
		bullets += 1
## Build real W and SkullActor bodies; invoke the production platform pickup pass.
func _run() -> void:
	await process_frame
	root.get_node("GameState").call("reset_run")
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	room.child_entered_tree.connect(_child_entered)
	var w: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	w.set_script(load("res://scene/actors/squad_actor.gd"))
	w.set("role_id", "w")
	room.add_child(w)
	w.set_physics_process(false)
	w.position = Vector2(200, 200)
	var skull: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	skull.set_script(load("res://scene/actors/skull_actor.gd"))
	room.add_child(skull)
	skull.set_physics_process(false)
	skull.position = Vector2(280, 200)
	skull.set("is_elevated", true)
	skull.set("is_controlled", false)
	await physics_frame
	await physics_frame
	for sample: int in range(6):
		w.call("_update_pickup_effects", 10.0)
		var item: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
		item.set("config", load("res://resources/pickups/pickup_spiral.tres"))
		item.position = w.position + Vector2(0, 6)
		room.add_child(item)
		## New drops are in the pickup group before body_entered is flushed by physics.
		skull.call("_collect_elevated_pickups")
		await physics_frame
		await physics_frame
		print("CONTACT_SAMPLE ",sample," w=",w.get("form_buff_time_left")," skull=",skull.get("form_buff_time_left")," item_alive=",is_instance_valid(item))
		_check(float(w.get("form_buff_time_left")) > 0.0, "W physically touching state pickup must receive it before remote SkullActor")
		_check(is_zero_approx(float(skull.get("form_buff_time_left"))), "remote SkullActor did not consume W's state pickup")
		var before: int = bullets
		w.call("_physics_process", 1.0 / 60.0)
		_check(bullets == before + 4, "physical receipt starts real automatic four-way bullets without surprise")
		_check((w.get_node("ArmedEffectSprite") as AnimatedSprite2D).visible, "physical receipt displays the floating cannon")
		if is_instance_valid(item):
			item.queue_free()
		await process_frame
	## W is closer but has not reached contact: remote AI must leave the state item for W.
	w.call("_update_pickup_effects", 10.0)
	w.set("is_controlled", true)
	var reserved: Node2D = _item(room, Vector2(224, 200), "spiral")
	skull.call("_collect_elevated_pickups")
	_check(not reserved.is_queued_for_deletion() and is_zero_approx(float(skull.get("form_buff_time_left"))), "AI does not vacuum a state pickup closer to the active player")
	w.position = reserved.position - Vector2(0, 6)
	await physics_frame
	await physics_frame
	skull.call("_collect_elevated_pickups")
	await process_frame
	_check(float(w.get("form_buff_time_left")) > 0.0 and not is_instance_valid(reserved), "reserved item is consumed when W really reaches it")
	## Remote AI retains useful pickups when the active player is farther away.
	w.position = Vector2(100, 200)
	await physics_frame
	var remote: Node2D = _item(room, Vector2(280, 220), "spiral")
	skull.call("_collect_elevated_pickups")
	_check(remote.is_queued_for_deletion() and float(skull.get("form_buff_time_left")) > 0.0, "AI remote collection still works when it is the nearest recipient")
	await process_frame
	var repeated: Node2D = _item(room, Vector2(280, 220), "spiral")
	skull.call("_collect_elevated_pickups")
	_check(not repeated.is_queued_for_deletion(), "already empowered AI leaves another state pickup available")
	skull.set("is_controlled", true)
	skull.call("_collect_elevated_pickups")
	_check(repeated.is_queued_for_deletion(), "controlled SkullActor can still refresh its own active state")
	await process_frame
	## The remote collector itself participates when it also really touches the item.
	w.call("_update_pickup_effects", 10.0)
	skull.call("_update_pickup_effects", 10.0)
	w.set("is_controlled", false)
	w.position = Vector2(200, 200)
	skull.position = Vector2(200, 206)
	await physics_frame
	var touching: Node2D = _item(room, Vector2(200, 206), "spiral")
	skull.call("_collect_elevated_pickups")
	_check(touching.is_queued_for_deletion() and float(skull.get("form_buff_time_left")) > 0.0 and is_zero_approx(float(w.get("form_buff_time_left"))), "physically touching controlled SkullActor outranks touching AI W")
	await process_frame
	skull.position = Vector2(280, 200)
	w.set("is_controlled", true)
	## A full shield cannot be forced onto the touching actor; the remote collector may accept it.
	skull.set("is_controlled", false)
	skull.set("shield_cells", 0.0)
	w.set("shield_cells", 3.0)
	w.position = Vector2(200, 200)
	await physics_frame
	var shield: Node2D = _item(room, w.position + Vector2(0, 6), "shield")
	skull.call("_collect_elevated_pickups")
	_check(shield.is_queued_for_deletion() and is_equal_approx(float(w.get("shield_cells")), 3.0) and is_equal_approx(float(skull.get("shield_cells")), 1.0), "contact rejection falls back to a useful remote shield recipient")
	await process_frame
	## Ordinary supplies near the active player are also left for the player; far from it the AI may collect.
	var rapid: Node2D = _item(room, Vector2(224, 200), "rapid")
	skull.call("_collect_elevated_pickups")
	_check(not rapid.is_queued_for_deletion() and is_zero_approx(float(skull.get("rapid_buff_time_left"))), "AI leaves an ordinary supply near the active player")
	w.position = Vector2(100, 400)
	await physics_frame
	skull.call("_collect_elevated_pickups")
	_check(rapid.is_queued_for_deletion() and float(skull.get("rapid_buff_time_left")) > 0.0, "AI collects an ordinary supply once the active player is away")
	w.position = Vector2(200, 200)
	await physics_frame
	await process_frame
	## Zero-HP last-stand members are still active recipients of state pickups.
	w.position = Vector2(100, 200)
	w.set("is_controlled", false)
	skull.call("_update_pickup_effects", 10.0)
	var king: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	king.set_script(load("res://scene/actors/squad_actor.gd"))
	king.set("role_id", "kingslayer")
	king.position = Vector2(200, 201)
	room.add_child(king)
	king.set_physics_process(false)
	king.set("current_hp", 0.0)
	king.set("last_stand_left", 2.0)
	king.set("is_controlled", true)
	await physics_frame
	var last_stand_item: Node2D = _item(room, Vector2(200, 206), "spiral")
	skull.call("_collect_elevated_pickups")
	_check(last_stand_item.is_queued_for_deletion() and float(king.get("sprint_time_left")) > 0.0 and is_zero_approx(float(skull.get("form_buff_time_left"))), "last-stand controlled contact remains eligible for state pickup")
	await process_frame
	await _test_ally_reservation(room, w, skull, king)
	_check(checks >= 50, "all reservation scenarios executed")
	print("PICKUP_PRIORITY checks=",checks," failures=",failures)
	room.queue_free()
	await process_frame
	## Flush deferred node and audio teardown before asking the engine to exit.
	current_scene = null
	for audio: Node in root.get_node("AudioManager").find_children("*", "AudioStreamPlayer", true, false):
		(audio as AudioStreamPlayer).stop()
		(audio as AudioStreamPlayer).stream = null
	await process_frame
	await create_timer(0.15).timeout
	quit.call_deferred(0 if failures == 0 else 1)
## Instantiate production resources at their final position before any physics signal flush.
func _item(room: Node2D, point: Vector2, kind: String) -> Node2D:
	var item: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
	item.set("config", load("res://resources/pickups/pickup_%s.tres" % kind))
	item.position = point
	room.add_child(item)
	return item

## All three teammate AIs plan around the same reservation; physical contact also waits until expiry.
func _test_ally_reservation(room: Node2D, w: Node2D, skull: Node2D, king: Node2D) -> void:
	var actors: Array[Node2D] = [w, king, skull]
	for actor: Node2D in actors:
		actor.connect("pickup_received", _trace_receipt)
	var scripts: Array[String] = ["res://scene/squad/squad_ai.gd", "res://scene/squad/kingslayer_ai.gd", "res://scene/squad/skull_ai.gd"]
	king.set("last_stand_left", 0.0)
	king.set("current_hp", 4.0)
	skull.set("is_elevated", false)
	for index: int in range(actors.size()):
		var target: Node2D = actors[index]
		var leader: Node2D = w if target != w else king
		for actor: Node2D in actors:
			actor.set("is_controlled", actor == leader)
			actor.call("_update_pickup_effects", 10.0)
			actor.set("sprint_time_left", 0.0)
			actor.position = Vector2(800, 800)
		leader.position = Vector2(200, 200)
		target.position = Vector2(240, 200)
		await physics_frame
		await physics_frame
		await process_frame
		var ai: Node = load(scripts[index]).new() as Node
		ai.set("target_body", target)
		ai.set("enabled", false)
		room.add_child(ai)
		var scanner: Node = ai.get("_support") as Node if index == 0 else ai
		scanner.set("target_body", target)
		scanner.set("enabled", false)
		scanner.call("_prepare", 0.0)
		var item: Node2D = _item(room, Vector2(250, 230), "spiral")
		_check(bool(item.call("should_yield_to_controlled", target)), scripts[index] + " reserves nearby leader's state even when AI is closer")
		_check(not (scanner.call("_scan_pickups") as Array).has(item), scripts[index] + " does not plan to take reserved state")
		var body: CollisionShape2D = target.get_node("CollisionShape2D") as CollisionShape2D
		target.position = item.position - body.position
		print("WAIT_BEGIN role=",scripts[index]," target=",target.position," leader=",leader.position," controlled=",leader.get("is_controlled")," item=",item.position," timer=",(item.get_node("LifetimeTimer") as Timer).time_left)
		await physics_frame
		await physics_frame
		_check(is_instance_valid(item) and not item.is_queued_for_deletion(), scripts[index] + " actual physical contact waits for leader")
		if not is_instance_valid(item):
			ai.queue_free()
			continue
		(item.get_node("LifetimeTimer") as Timer).start(1.19)
		_check((scanner.call("_scan_pickups") as Array).has(item), scripts[index] + " may plan to salvage state in its final 1.2 seconds")
		await physics_frame
		await physics_frame
		var active: float = float(target.get("sprint_time_left")) if target == king else float(target.get("form_buff_time_left"))
		_check(not is_instance_valid(item) and active > 0.0, scripts[index] + " standing AI salvages before expiry without reentering")
		ai.queue_free()
		await process_frame
	## Expiring supplies still belong to a physically touching leader, even if AI's signal arrives first.
	for actor: Node2D in actors:
		actor.set("is_controlled", actor == w)
		actor.position = Vector2(800, 800)
		actor.call("_update_pickup_effects", 10.0)
	w.position = Vector2(200, 200)
	skull.position = Vector2(200, 206)
	await physics_frame
	await physics_frame
	await process_frame
	var shared_last_chance: Node2D = _item(room, Vector2(200, 206), "spiral")
	(shared_last_chance.get_node("LifetimeTimer") as Timer).start(1.0)
	shared_last_chance.call("_on_body_entered", skull)
	_check(shared_last_chance.is_queued_for_deletion() and float(w.get("form_buff_time_left")) > 0.0 and is_zero_approx(float(skull.get("form_buff_time_left"))), "expiring state still honors actual controlled contact before AI signal")
	await process_frame
	## Leaving the reserved area releases a standing AI immediately, without waiting for expiry.
	for actor: Node2D in actors:
		actor.set("is_controlled", actor == w)
		actor.position = Vector2(800, 800)
	w.position = Vector2(200, 200)
	skull.position = Vector2(252, 228)
	skull.call("_update_pickup_effects", 10.0)
	await physics_frame
	var abandoned: Node2D = _item(room, skull.position, "spiral")
	await physics_frame
	await physics_frame
	_check(is_instance_valid(abandoned), "AI leaves state while leader remains nearby")
	w.position = Vector2(800, 800)
	await physics_frame
	await physics_frame
	_check(not is_instance_valid(abandoned) and float(skull.get("form_buff_time_left")) > 0.0, "standing AI collects after leader leaves the reservation radius")

## Record the authoritative recipient for timing-sensitive physical contact cases.
func _trace_receipt(message: String) -> void:
	print("RESERVATION_RECEIPT ", message)
