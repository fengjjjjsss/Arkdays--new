## ===== 批量真实战斗试玩：确定seed、固定物理步长、保留逐角色事件 =====
extends SceneTree

## autoload准备完成后载入场景和战斗组件。
func _initialize() -> void:
	call_deferred("_run")

## 用实际物理帧运行所有episode；时间加速时同步提高物理tick维持60Hz模拟步长。
func _run() -> void:
	await process_frame
	var options: Dictionary = {"cases": "all", "rounds": "2", "seconds": "25", "speed": "4", "seed": "10301", "modes": "duet"}
	for argument: String in OS.get_cmdline_user_args():
		var pieces: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if pieces.size() == 2:
			options[pieces[0]] = pieces[1]
	var speed: float = maxf(float(options["speed"]), 1.0)
	Engine.physics_ticks_per_second = int(60.0 * speed)
	Engine.max_physics_steps_per_frame = int(8.0 * speed)
	Engine.time_scale = speed
	var packed: PackedScene = load("res://scene/ai_combat_lab.tscn") as PackedScene
	var definitions: Array[String] = ["bullet_storm", "explosions", "corner_cover", "fast_enemies", "high_threat", "crowd", "split_paths", "enemies_and_pickups", "partner_surrounded", "rescue_under_fire", "pompeii", "narrow_gate", "both_downed", "elite_bombers", "mixed_bombers"]
	var cases: PackedStringArray = PackedStringArray(definitions) if options["cases"] == "all" else str(options["cases"]).split(",")
	var episodes: Array[Dictionary] = []
	for mode: String in str(options["modes"]).split(","):
		for round_index: int in range(int(options["rounds"])):
			for case_id: String in cases:
				if mode != "duet" and case_id in ["pompeii", "rescue_under_fire", "partner_surrounded", "both_downed"]:
					continue
				var room: Node = packed.instantiate()
				room.set("auto_start", false)
				root.add_child(room)
				current_scene = room
				await process_frame
				for sync_frame: int in range(3):
					await process_frame
					await physics_frame
				var case_seed: int = int(options["seed"]) + round_index * 101 + definitions.find(case_id) * 17
				var fingerprints_before: Dictionary = _source_fingerprints()
				room.call("begin_episode", case_id, case_seed, maxf(float(options["seconds"]), 100.0) if case_id == "pompeii" else float(options["seconds"]), mode)
				while not room.get("episode_done"):
					await physics_frame
				var snapshot: Dictionary = room.call("episode_snapshot")
				snapshot["source_sha256_before"] = fingerprints_before
				snapshot["source_sha256_after"] = _source_fingerprints()
				episodes.append(snapshot)
				print("AI_EPISODE: " + JSON.stringify(snapshot))
				room.queue_free()
				await process_frame
				await physics_frame
	var file: FileAccess = FileAccess.open("res://.godot/ai_combat_lab_results.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"episodes": episodes, "physics_hz": Engine.physics_ticks_per_second, "time_scale": speed}, "\t"))
	file.close()
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	await create_timer(0.4, true, false, true).timeout
	var audio_manager: Node = root.get_node_or_null("AudioManager")
	if audio_manager != null:
		audio_manager.queue_free()
	await process_frame
	await process_frame
	print("AI_COMBAT_LAB_COMPLETE: episodes=%d" % episodes.size())
	quit(0)
## 每个案例记录实际战斗和夹具脚本版本，后续对照可审计。
func _source_fingerprints() -> Dictionary:
	var result: Dictionary = {}
	for path: String in ["scene/squad/squad_ai.gd", "scene/squad/kingslayer_ai.gd", "scene/squad/squad_ai_base.gd", "scene/squad/ai_controller.gd", "scene/actors/squad_actor.gd", "resources/enemies/common/enemy.gd", "resources/enemies/common/boss.gd", "scene/actors/player.gd", "scene/combat/bullet.gd", "scene/floor2/floor2_telegraph.gd", "scene/effects/bomb_marker.gd", "scene/dev/ai_combat_lab.gd", "_tools/diagnostics/play_ai_combat_lab.gd"]:
		result[path] = FileAccess.get_sha256("res://" + path)
	return result
