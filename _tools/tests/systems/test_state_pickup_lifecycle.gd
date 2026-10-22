## ===== W state pickup without surprise effects: actual physics and bullet lifetime =====
extends SceneTree
var spawned: int = 0
var failures: int = 0
var checks: int = 0
var notices: int = 0
## Load game scripts after autoload initialization.
func _initialize() -> void:
	_run.call_deferred()
## Count real bullets entering the actual room, before muzzle collision is resolved.
func _child_entered(child: Node) -> void:
	var script: Script = child.get_script() as Script
	if script != null and script.resource_path == "res://scene/combat/bullet.gd":
		spawned += 1
## Record accepted pickups, independently from bullet production.
func _notice(_message: String) -> void:
	notices += 1
## Test exact runtime pickup config in single-W and recruited-W rooms.
func _run() -> void:
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	var maps: Array[String] = ["res://scene/chapter3/chapter3_sandridge.tscn", "res://scene/chapter3/chapter3_quarry.tscn", "res://scene/chapter4/chapter4_normal_1.tscn"]
	for map_index: int in range(maps.size()):
		change_scene_to_file(maps[map_index])
		await process_frame
		await process_frame
		var room: Node2D = current_scene as Node2D
		for frame: int in range(240):
			await physics_frame
		var manager: Node = room.get_node_or_null("MainlineSquad")
		if manager != null and bool(manager.get("cinematic")):
			manager.call("_finish_story")
		if manager != null:
			manager.set("_hint_pending", false)
		room.set_process(false)
		room.set_physics_process(false)
		var battle: Node = room.get_node_or_null("Battle")
		if battle != null:
			battle.set_process(false)
			battle.set_physics_process(false)
		var wave: Node = room.get_node_or_null("WaveSpawner")
		if wave != null:
			wave.set("enabled", false)
			wave.set_process(false)
			wave.set_physics_process(false)
		for enemy: Node in get_nodes_in_group(&"enemy"):
			enemy.queue_free()
		var player: Node2D = room.get_node("Player") as Node2D
		player.set("dev_invincible", true)
		player.set("ai_move_input", Vector2.ZERO)
		player.set("ai_shoot_input", Vector2.ZERO)
		player.set("ai_enabled", false)
		if player.get("is_controlled") != null:
			player.set("is_controlled", true)
		if manager != null:
			for ai: Node in manager.get("_ais"):
				ai.set("enabled", false)
			for member: Node2D in manager.get("members"):
				if member != player:
					member.position = Vector2(-2000, -2000)
		player.connect("pickup_received", _notice)
		room.child_entered_tree.connect(_child_entered)
		var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
		var positions: Array[Vector2] = [player.global_position]
		for cell: Vector2i in ground.get_used_cells():
			var td: TileData = ground.get_cell_tile_data(cell)
			if td != null and (ground.tile_set.get_physics_layers_count() == 0 or td.get_collision_polygons_count(0) == 0):
				positions.append(ground.to_global(ground.map_to_local(cell)) - Vector2(0, 6))
		var samples: int = 0
		for index: int in range(0, positions.size(), maxi(1, positions.size() / 6)):
			player.global_position = positions[index]
			player.call("_update_pickup_effects", 10.0)
			await physics_frame
			var before: int = spawned
			var before_notices: int = notices
			var item: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
			item.set("config", load("res://resources/pickups/pickup_spiral.tres"))
			item.global_position = player.global_position + Vector2(0, 6)
			room.add_child(item)
			for frame: int in range(45):
				await physics_frame
			checks += 1
			samples += 1
			var remaining: float = float(player.get("form_buff_time_left"))
			var timer: Timer = player.get_node("ShootingTimer") as Timer
			var alive: int = 0
			for child: Node in room.get_children():
				var script: Script = child.get_script() as Script
				if script != null and script.resource_path == "res://scene/combat/bullet.gd" and not child.is_queued_for_deletion():
					alive += 1
			print("SAMPLE map=",map_index," pos=",player.position," picked=",notices-before_notices," buff=",remaining," spawned=",spawned-before," alive=",alive," timer=",timer.time_left," timer_mode=",timer.process_mode," can_process=",timer.can_process())
			if notices == before_notices or remaining <= 0.0 or spawned-before < 4:
				failures += 1
			if is_instance_valid(item):
				item.queue_free()
		print("ROOM_DONE ",map_index," samples=",samples)
	print("W_STATE_LIFECYCLE checks=",checks," failures=",failures)
	quit(0 if failures == 0 else 1)