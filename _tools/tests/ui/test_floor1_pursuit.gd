## ===== First-floor patrol completion and physical pursuit regression =====
extends SceneTree
var failures: int = 0
var checks: int = 0
## Start after autoload initialization.
func _initialize() -> void:
	call_deferred("_run")
## Exercise real room walls and both troublesome enemy bodies.
func _run() -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	for index: int in range(5):
		if "--legacy" in OS.get_cmdline_user_args() and index != 2:
			continue
		var room: Node2D = (load("res://scene/floor1/floor1_%d.tscn" % index) as PackedScene).instantiate() as Node2D
		room.set_script(null)
		for key: String in ["WaveSpawner", "UI", "LevelGate"]:
			var runtime: Node = room.get_node_or_null(key)
			if runtime != null:
				runtime.free()
		root.add_child(room)
		current_scene = room
		for child: Node in room.find_children("*", "", true, false):
			child.set_process(false)
			child.set_physics_process(false)
			if child is Timer:
				(child as Timer).stop()
		paused = false
		await physics_frame
		await physics_frame
		var player: Node2D = room.get_node("Player") as Node2D
		player.set("dev_invincible", true)
		if "--legacy" in OS.get_cmdline_user_args():
			room.scene_file_path = "res://scene/game.tscn"
		var router: RefCounted = load("res://scene/world/ground_route_grid.gd").for_room(room)
		var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
		var goal_cell: Vector2i = router.call("nearest_open", player.global_position)
		var goal: Vector2 = ground.to_global(ground.map_to_local(goal_cell))
		player.global_position = goal
		var checkpoints: Array[Vector2] = []
		for child: Node in room.get_children():
			if child is Marker2D and not child.name.begins_with("Spawn"):
				var cell: Vector2i = router.call("nearest_open", (child as Node2D).global_position)
				var center: Vector2 = ground.to_global(ground.map_to_local(cell))
				if not checkpoints.has(center):
					checkpoints.append(center)
		print("ROOM ", index, " checkpoints=", checkpoints)
		for kind: String in ["enemy_shelled", "enemy_fast"]:
			for point: Vector2 in checkpoints:
				var enemy: Node2D = (load(EnemyPaths.scene_path(kind)) as PackedScene).instantiate() as Node2D
				if "--legacy" in OS.get_cmdline_user_args() and kind == "enemy_shelled":
					var original_config: Resource = (enemy.get("config") as Resource).duplicate()
					original_config.set("collision_radius", 8.0)
					enemy.set("config", original_config)
				room.add_child(enemy)
				enemy.set_process(false)
				enemy.set_physics_process(false)
				enemy.global_position = point
				player.global_position = goal
				if kind == "enemy_shelled":
					var builder: Node = room.get_node_or_null("LevelBuilder")
					if builder != null:
						enemy.set("nav_map_override", builder.get("wide_navigation_map"))
				enemy.call("set_patrol_points", [point] as Array[Vector2])
				enemy.set("slide_lock_timer", 1.0)
				enemy.set("slide_direction", Vector2.LEFT)
				enemy.call("_advance_patrol_if_reached")
				checks += 1
				if int(enemy.get("nav_mode")) != 0 or float(enemy.get("slide_lock_timer")) > 0.0:
					failures += 1
					push_error("patrol completion failed to reset pursuit state")
				var initial: float = enemy.global_position.distance_to(player.global_position)
				var best: float = initial
				var max_step: float = 0.0
				for frame: int in range(1800):
					paused = false
					await physics_frame
					var previous: Vector2 = enemy.global_position
					enemy.call("_physics_process", 1.0 / 60.0)
					max_step = maxf(max_step, previous.distance_to(enemy.global_position))
					best = minf(best, enemy.global_position.distance_to(player.global_position))
					if best < 22.0:
						break
				checks += 1
				if best > 22.0:
					failures += 1
					print("FAIL room=", index, " kind=", kind, " cp=", point, " pos=", enemy.global_position, " initial=", initial, " best=", best, " path=", enemy.get("nav_path"), " pi=", enemy.get("nav_path_index"), " mode=", enemy.get("nav_mode"))
				checks += 1
				if max_step > 0.6:
					failures += 1
					push_error("pursuit used an unbounded physical step: " + str(max_step))
				if not "--legacy" in OS.get_cmdline_user_args():
					var finish: Array[Vector2] = [enemy.global_position]
					enemy.call("set_patrol_points", finish, 1, true)
					enemy.call("_advance_patrol_if_reached")
					checks += 1
					if int(enemy.get("nav_mode")) != 1 or int(enemy.get("_patrol_lap")) != 1:
						failures += 1
						push_error("patrol loop was skipped")
					enemy.call("_advance_patrol_if_reached")
					checks += 1
					if int(enemy.get("nav_mode")) != 0:
						failures += 1
						push_error("completed loop did not resume pursuit")
					enemy.call("set_patrol_points", finish, 0, false)
					enemy.call("_advance_patrol_if_reached")
					checks += 1
					if not bool(enemy.get("_hold_patrol_position")) or int(enemy.get("nav_mode")) != 1:
						failures += 1
						push_error("explicit garrison order was lost")
				enemy.free()
		current_scene = null
		room.free()
		await physics_frame
	print("FLOOR1_PURSUIT checks=", checks, " failures=", failures)
	quit(1 if failures > 0 else 0)