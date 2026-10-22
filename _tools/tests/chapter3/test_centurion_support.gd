## ===== Actual nodes: Centurion shared buff, stun, dismount and terrain destruction =====
extends "res://_tools/tests/support/test_harness.gd"
var world: Node2D

## Begin only after autoloads exist.
func _initialize() -> void:
	call_deferred("_run")

## Accumulate behavioral assertions rather than masking later failures.
## Create real combat units while explicit stepping controls weapon clocks.
func spawn(key: String) -> Node2D:
	var unit: Node2D = (load((EnemyPaths.scene_path(key) if key.begins_with("enemy_") else "res://scene/" + key + ".tscn")) as PackedScene).instantiate() as Node2D
	world.add_child(unit)
	unit.position = Vector2(500, 330)
	unit.set_physics_process(false)
	return unit

## Run actual actor and terrain tests in one isolated world.
func _run() -> void:
	await process_frame
	world = Node2D.new()
	root.add_child(world)
	current_scene = world
	var training: Node2D = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate() as Node2D
	training.position = Vector2(9000, 9000)
	world.add_child(training)
	await process_frame
	await physics_frame
	training.set_process(false)
	training.set_physics_process(false)
	for ai: Node in training.get("_ais"):
		ai.set_physics_process(false)
	var members: Array = training.get("members")
	var skull: Node2D = null
	for actor: Node2D in members:
		actor.set_physics_process(false)
		actor.set("is_controlled", false)
		actor.set("ai_move_input", Vector2.RIGHT)
		actor.set("ai_shoot_input", Vector2.RIGHT)
		actor.set("current_hp", 10.0)
		actor.set("shield_cells", 0)
		actor.call("receive_centurion_wave", actor.global_position - Vector2.RIGHT, 0.0)
		check(actor.get("centurion_stun_left") == 0.0, str(actor.get("role_id")) + " first wave harmless unstunned")
		actor.call("receive_centurion_wave", actor.global_position - Vector2.RIGHT, 0.0)
		check(is_equal_approx(float(actor.get("centurion_stun_left")), 1.2), "second wave stuns " + str(actor.get("role_id")))
		var start: Vector2 = actor.global_position
		actor.call("_physics_process", 0.1)
		check(actor.global_position.is_equal_approx(start), "stun blocks movement " + str(actor.get("role_id")))
		check(actor.get("current_hp") == 10.0, "wave has zero damage " + str(actor.get("role_id")))
		## 小丑盒子现在由"惊喜I"解锁，先手动解锁，才能验证"晕眩期间不能放盒子"。
		## 注意：--script 测试里静态引用 GameState 会在注册前编译失败，必须动态取节点。
		var state: Node = root.get_node_or_null("GameState")
		if state != null:
			state.set("w_bomb_unlocked", true)
		check(not bool(actor.call("try_place_time_bomb")), "stun blocks bombs " + str(actor.get("role_id")))
		if state != null:
			state.set("w_bomb_unlocked", false)
		actor.call("_update_centurion_control", 1.3)
		check(actor.get("centurion_stun_left") == 0.0, "stun expires " + str(actor.get("role_id")))
		actor.call("receive_centurion_wave", start, 0.0)
		actor.call("_update_centurion_control", 4.1)
		actor.call("receive_centurion_wave", start, 0.0)
		check(actor.get("centurion_stun_left") == 0.0, "old wave hit expires " + str(actor.get("role_id")))
		actor.call("receive_centurion_wave", start, 0.0)
		check(actor.get("centurion_stun_left") > 0.0, "real stun exists before defeat " + str(actor.get("role_id")))
		actor.call("force_down")
		actor.call("_physics_process", 10.0)
		actor.call("revive")
		check(actor.get("centurion_stun_left") == 0.0 and actor.get("_centurion_wave_window") == 0.0, "revival discards old stun and window " + str(actor.get("role_id")))
		actor.call("receive_centurion_wave", start, 0.0)
		actor.call("force_down")
		actor.call("_physics_process", 10.0)
		actor.call("revive")
		actor.call("receive_centurion_wave", start, 0.0)
		check(actor.get("centurion_stun_left") == 0.0, "single pre-defeat wave cannot join post-rescue wave " + str(actor.get("role_id")))
		actor.call("receive_centurion_wave", start, 0.0)
		actor.call("reset_member")
		check(actor.get("centurion_stun_left") == 0.0 and actor.get("_centurion_wave_hits") == 0, "retry reset discards status " + str(actor.get("role_id")))
		actor.set("current_hp", 10.0)
		if actor.get("role_id") == "skullshatterer":
			skull = actor
	var single: Node2D = spawn("player")
	single.set("ai_enabled", true)
	single.set("ai_move_input", Vector2.RIGHT)
	single.set("ai_shoot_input", Vector2.RIGHT)
	single.set("is_invincible", true)
	single.set("invincible_time_left", 1.0)
	var solo_hp: float = single.get("current_hp")
	single.call("receive_centurion_wave", single.global_position - Vector2.RIGHT, 0.0)
	single.call("receive_centurion_wave", single.global_position - Vector2.RIGHT, 0.0)
	var solo_start: Vector2 = single.global_position
	single.call("_physics_process", 0.1)
	check(single.global_position.is_equal_approx(solo_start), "single player stun blocks input motion")
	check(single.get("current_hp") == solo_hp and single.get("is_invincible") == true, "wave preserves ordinary damage iframe")
	single.queue_free()
	## 击退：总位移严格等于 WAVE_PUSH_DISTANCE，逐帧减速、没有末帧瞬移。
	var pushed: Node2D = spawn("player")
	pushed.position = Vector2(700, 330)
	var push_start: Vector2 = pushed.global_position
	pushed.call("receive_centurion_wave", push_start - Vector2.RIGHT * 20.0)
	var push_steps: Array[float] = []
	var last: Vector2 = push_start
	for frame: int in range(30):
		pushed.call("_update_centurion_control", 1.0 / 60.0)
		push_steps.append(pushed.global_position.x - last.x)
		last = pushed.global_position
	var push_total: float = pushed.global_position.x - push_start.x
	var easing: bool = push_steps[0] > 0.0
	for index: int in range(1, push_steps.size()):
		easing = easing and push_steps[index] <= push_steps[index - 1] + 0.0001
	check(absf(push_total - float(pushed.get("WAVE_PUSH_DISTANCE"))) < 0.05, "wave push travels exactly its distance (%.2f)" % push_total)
	check(easing and push_steps.max() < 1.6, "wave push decelerates without a final snap")
	check(absf(pushed.global_position.y - push_start.y) < 0.01, "wave push follows the outward direction")
	pushed.queue_free()
	var drone: Node2D = spawn("enemy_drone_weilong")
	drone.call("apply_centurion_inspiration")
	drone.set("_cooldown", 5.0)
	drone.set_meta(&"attack_suppressed", true)
	drone.call("_physics_process", 0.8)
	check(is_equal_approx(float(drone.get("_cooldown")), 4.0), "drone attack clock inspired")
	drone.call("_physics_process", 5.1)
	check(drone.get("centurion_inspiration_left") == 0.0, "independent drone physics expires inspiration")
	drone.queue_free()
	var unit: Node2D = spawn("enemy_sarkaz_blade")
	var base_speed: float = unit.call("_get_speed")
	var shared_config: Resource = unit.get("config")
	var config_speed: float = shared_config.get("move_speed")
	unit.call("apply_centurion_inspiration")
	check(is_equal_approx(float(unit.call("_get_speed")), base_speed * 1.25), "inspired movement +25 percent")
	unit.call("_update_centurion_inspiration", 3.0)
	unit.call("apply_centurion_inspiration")
	check(unit.get("centurion_inspiration_left") == 5.0, "refresh duration")
	check(unit.call("get_centurion_attack_multiplier") == 1.25, "refresh does not stack")
	check(shared_config.get("move_speed") == config_speed, "shared resource immutable")
	unit.set("_cooldown", 5.0)
	unit.set_meta(&"attack_suppressed", true)
	unit.call("_physics_process", 0.8)
	check(is_equal_approx(float(unit.get("_cooldown")), 4.0), "ordinary attack clock gains 25 percent")
	unit.call("_update_centurion_inspiration", 5.1)
	check(is_equal_approx(float(unit.call("_get_speed")), base_speed), "inspiration expires")
	unit.remove_meta(&"attack_suppressed")
	var w: Node2D = members[0]
	w.global_position = unit.global_position + Vector2(15, 0)
	w.set("is_invincible", false)
	w.set("dev_invincible", false)
	w.set("centurion_stun_left", 0.0)
	unit.set("_aim", Vector2.RIGHT)
	unit.call("apply_centurion_inspiration")
	unit.call("_finish_attack")
	check(w.get("current_hp") == 9.0, "inspiration leaves sword damage one")
	unit.queue_free()
	var caster: Node2D = spawn("enemy_sarkaz_caster")
	caster.set("caster_laser_length", 195.0)
	caster.set("caster_attack_interval", 3.0)
	caster.set("_aim", Vector2.RIGHT)
	caster.call("apply_centurion_inspiration")
	caster.call("_start_laser", w)
	var laser: Node2D = caster.get("_laser")
	laser.set_physics_process(false)
	check(laser.get("reach") == 195.0, "elite laser instance length")
	laser.call("_physics_process", 0.4)
	check(is_equal_approx(float(laser.get("_elapsed")), 0.5), "independent live laser clock inspiration")
	caster.call("_cancel_laser")
	caster.queue_free()
	await process_frame
	var room: Node = (load("res://scene/chapter3/chapter3_heart.tscn") as PackedScene).instantiate()
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	room.remove_child(ground)
	ground.owner = null
	world.add_child(ground)
	var platforms: Array = []
	for child: Node in room.get_children():
		if child.get_script() == load("res://scene/world/tactical_platform.gd"):
			room.remove_child(child)
			child.owner = null
			world.add_child(child)
			platforms.append(child)
	room.free()
	await physics_frame
	await physics_frame
	var platform: Node2D = platforms[0]
	skull.global_position = platform.global_position + Vector2(32, 0)
	check(bool(platform.call("try_mount", skull)), "actual skull mounts actual 32px platform")
	skull.set("platform", platform)
	skull.set("is_elevated", true)
	skull.set("mount_cooldown", 8.0)
	check(bool(platform.call("force_dismount", skull)), "forced safe dismount bypasses cooldown")
	check(not bool(skull.get("is_elevated")) and skull.get("platform") == null, "dismount clears elevation and ownership")
	check(int(skull.get("collision_mask")) & 16 != 0, "dismount restores body collision")
	var guard: Node2D = spawn("enemy_sarkaz_caster")
	guard.global_position = platform.global_position + Vector2(32, 0)
	check(bool(platform.call("try_mount_enemy", guard)), "enemy owns platform")
	var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").for_room(world)
	var grid: AStarGrid2D = routes.get("grid") as AStarGrid2D
	var cell: Vector2i = ground.local_to_map(ground.to_local(platform.global_position - Vector2(8, 8)))
	check(grid.is_point_solid(cell), "baked platform originally blocks routing")
	var ray: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(platform.global_position - Vector2(40, 0), platform.global_position + Vector2(40, 0), 16)
	check(not world.get_world_2d().direct_space_state.intersect_ray(ray).is_empty(), "real platform collision exists before destruction")
	platform.call("destroy_platform")
	await physics_frame
	await physics_frame
	check(world.get_world_2d().direct_space_state.intersect_ray(ray).is_empty(), "real tile and node platform collision removed")
	check(platform.get("destroyed") == true and platform.get("collision_layer") == 0, "destroy removes node collision")
	check(not bool(guard.get("on_platform")) and not bool(guard.get("is_dead")), "enemy falls alive")
	check(not grid.is_point_solid(cell), "existing enemy route cache reopens footprint")
	check(ground.get_cell_source_id(cell) == 0 and ground.get_cell_atlas_coords(cell) == Vector2i(4, 0), "baked tile permanently becomes gravel")
	check(ground.get_cell_tile_data(cell).get_collision_polygons_count(1) == 0, "gravel has no platform physics")
	check(not bool(platform.call("try_mount", skull)), "destroyed platform cannot remount")
	platform.call("destroy_platform")
	check(not grid.is_point_solid(cell), "destruction idempotent")
	world.queue_free()
	await process_frame
	print("CENTURION_SUPPORT_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
