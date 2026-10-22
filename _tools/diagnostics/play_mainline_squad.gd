extends SceneTree

## ===== 正式主线0-4自动托管实战，保留剧情/原地图/真实波次 =====
var _spawned: int = 0
var _kills: int = 0
var _seen: Dictionary = {}
var _episodes: Array[Dictionary] = []

## autoload就绪后加载正式房间。
func _initialize() -> void:
	call_deferred("_run")

## 仅统计原WaveSpawner实际出生与真实死亡，不生成实验敌人。
func _on_child(child: Node) -> void:
	if child.has_method("_take_damage") and not _seen.has(child.get_instance_id()):
		_seen[child.get_instance_id()] = true
		_spawned += 1
		child.tree_exiting.connect(_on_enemy_exit.bind(child))

## 死亡对象离树时记录真实击杀。
func _on_enemy_exit(enemy: Node) -> void:
	if is_instance_valid(enemy) and bool(enemy.get("is_dead")):
		_kills += 1

## F1已有托管接口控制W进行完整实战，不改生命/伤害/敌人/波次。
func _run() -> void:
	Engine.time_scale = 6.0
	Engine.physics_ticks_per_second = 360
	Engine.max_physics_steps_per_frame = 48
	var gs: Node = root.get_node("GameState")
	for round_index: int in range(2):
		paused = false
		gs.call("reset_run")
		seed(10401 + round_index * 101)
		_spawned = 0
		_kills = 0
		_seen.clear()
		change_scene_to_file("res://scene/floor1/floor1_4.tscn")
		await scene_changed
		var room: Node = current_scene
		room.child_entered_tree.connect(_on_child)
		for frame: int in range(6):
			await process_frame
			await physics_frame
		var manager: Node = room.get_node("MainlineSquad")
		manager.call("set_player_autoplay", true)
		var elapsed: float = 0.0
		var reason: String = "time_limit"
		while elapsed < 600.0:
			await physics_frame
			elapsed += 1.0 / 60.0
			if bool(manager.get("failed")):
				reason = "team_downed"
				break
			if bool(manager.get("_combat_cleared")) and not bool(manager.get("cinematic")):
				reason = "cleared"
				break
		var members: Array = manager.get("members")
		var result: Dictionary = {"seed": 10401 + round_index * 101, "reason": reason, "seconds": elapsed, "kills": _kills, "spawned": _spawned, "wave": mini(6, int(room.get_node("WaveSpawner").get("_current_wave_index")) + 1), "w_hp": members[0].get("current_hp"), "k_hp": members[1].get("current_hp"), "gate_active": room.get_node("LevelGate").get("gate_active"), "unlocked": gs.get("kingslayer_unlocked")}
		_episodes.append(result)
		print("MAINLINE_COMBAT_EPISODE: " + JSON.stringify(result))
		paused = false
		room.queue_free()
		await process_frame
		await process_frame
	var file: FileAccess = FileAccess.open("res://.godot/mainline_squad_combat.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"episodes": _episodes}, "  "))
	file.close()
	var audio: Node = root.get_node_or_null("AudioManager")
	if audio != null:
		audio.call("stop_bgm")
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	await create_timer(3.7, true, false, true).timeout
	if audio != null:
		for channel: Node in audio.get_children():
			if channel is AudioStreamPlayer:
				(channel as AudioStreamPlayer).stop()
				(channel as AudioStreamPlayer).stream = null
	await process_frame
	print("MAINLINE_COMBAT_COMPLETE")
	quit(0)
