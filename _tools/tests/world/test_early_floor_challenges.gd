## ===== 四张挑战地图：资源、真实入场、波次和安全出口 =====
extends "res://_tools/tests/support/test_harness.gd"

## 等待autoload。
func _initialize() -> void:
	_run.call_deferred()

## 各挑战图现行波数（gameplay.md 的删波规则之后）。
const CHALLENGE_WAVES: Dictionary = {"floor2_hard": 4, "floor2_extreme": 5, "chapter3_hard": 5, "chapter3_extreme": 5}

## 记录失败并保留后续独立检查。
## 加载真实波次与驻守，另验证各普通地图的双出口碰撞。
func _run() -> void:
	var state: Node = root.get_node("GameState")
	for chapter: int in [2, 3]:
		for tier: String in ["hard", "extreme"]:
			state.call("reset_run")
			state.set("kingslayer_unlocked", true)
			var id: String = ("floor2_" if chapter == 2 else "chapter3_") + tier
			var path: String = "res://scene/%s/%s.tscn" % ["floor2" if chapter == 2 else "chapter3", id]
			check(change_scene_to_file(path) == OK, "load " + id)
			for frame: int in range(12):
				await process_frame
				await physics_frame
			var room: Node = current_scene
			var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
			check(ground.get_used_cells().size() >= 32 * 24, "saved map cells")
			var spawner: Node = room.get_node("WaveSpawner")
			spawner.set("enabled", false)
			var config: Resource = spawner.get("level_config")
			check((config.get("waves") as Array).size() == int(CHALLENGE_WAVES[id]), "challenge wave count")
			check((room.get("initial_guards") as Array).size() >= 2, "garrisons configured")
			check((spawner.get("_alive_enemies") as Array).size() >= 2, "garrisons instantiated")
			check(not room.get_node("MainlineSquad").get("failed"), "party alive on entry")
			var gate: Node2D = room.get_node("LevelGate") as Node2D
			var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
			query.position = gate.global_position
			query.collision_mask = 1
			check(gate.get_world_2d().direct_space_state.intersect_point(query).is_empty(), "authored exit not in wall")
	for chapter: int in [2, 3]:
		var route: RefCounted = load("res://scene/world/early_floor_route.gd").new()
		route.call("start", chapter, 41)
		var total: int = int(route.call("room_count"))
		while (route.get("visited") as Array).size() < total:
			var descriptor: Dictionary = route.call("current_room")
			state.call("reset_run")
			state.set("kingslayer_unlocked", true)
			state.set("early_floor_route_state", route.call("capture"))
			check(change_scene_to_file(str(descriptor["scene_path"])) == OK, "route room actual load")
			for frame: int in range(10):
				await process_frame
				await physics_frame
			var flow: Node = current_scene.get_node("EarlyFloorFlow")
			var gates: Array = flow.get("gates")
			if gates.size() > 1:
				check((gates[0] as Node2D).position.distance_to((gates[1] as Node2D).position) >= 80.0, "split gates separated")
			for gate: Node2D in gates:
				var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
				query.position = gate.global_position
				query.collision_mask = 1 | 16
				check(gate.get_world_2d().direct_space_state.intersect_point(query).is_empty(), "route exit safe")
			var options: Array = route.call("choices")
			check(not options.is_empty(), "next route exists")
			check(bool(route.call("choose", str(options[0]["id"]))), "next route legal")
	current_scene.queue_free()
	current_scene = null
	for voice: Node in root.get_node("AudioManager").get_children():
		if voice is AudioStreamPlayer:
			(voice as AudioStreamPlayer).stop()
			(voice as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("EARLY_MAP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
