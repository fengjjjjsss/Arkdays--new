## ===== 正式0-4双AI批量实战驱动 =====
extends SceneTree

## 等待autoload准备后运行，避免测试脚本编译顺序影响角色。
func _initialize() -> void:
	call_deferred("_run")

## 用固定60Hz模拟步长加速，每局使用全新正式地图与双AI。
func _run() -> void:
	var options: Dictionary = {"rounds": "3", "seconds": "600", "speed": "6", "seed": "10301"}
	for argument: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if parts.size() == 2:
			options[parts[0]] = parts[1]
	var speed: float = float(options["speed"])
	Engine.physics_ticks_per_second = int(60.0 * speed)
	Engine.max_physics_steps_per_frame = int(8.0 * speed)
	Engine.time_scale = speed
	var episodes: Array[Dictionary] = []
	for round_index: int in range(int(options["rounds"])):
		var room: Node = load("res://scene/dev/map4_squad_test.gd").new()
		room.set("auto_start", false)
		root.add_child(room)
		current_scene = room
		for sync: int in range(4):
			await process_frame
			await physics_frame
		room.call("begin_episode", "map4", int(options["seed"]) + round_index * 101, float(options["seconds"]))
		while not room.get("episode_done"):
			await physics_frame
		episodes.append(room.call("episode_snapshot"))
		room.set_process(false)
		room.set_physics_process(false)
		room.queue_free()
		await process_frame
		await physics_frame
	var file: FileAccess = FileAccess.open("res://.godot/map4_dual_ai_results.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"episodes": episodes, "simulation_hz": 60, "speed": speed}, "\t"))
	file.close()
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.4, true, false, true).timeout
	print("MAP4_TEST_COMPLETE: episodes=%d" % episodes.size())
	quit(0)
