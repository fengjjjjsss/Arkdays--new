## ===== 百夫长实际三AI观察：不强杀、不无敌，独立报告结果 =====
extends SceneTree
var room: Node2D
var records: Array[Dictionary] = []

## 等待自动加载完成，允许命令行选择原始或成长队伍。
func _initialize() -> void:
	call_deferred("_run")

## 按真实物理帧推进，观察全部阶段是否自然可达，不冒充通关测试。
func _run() -> void:
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	var grown: bool = "grown" in OS.get_cmdline_user_args()
	if grown:
		gs.set("damage_bonus", 3)
		gs.set("fire_bonus", 0.6)
		gs.set("speed_bonus", 0.3)
		gs.set("skill_capacity_upgrade", true)
		gs.set("shield_capacity_upgrade", true)
		gs.set("explosion_resistance", 1)
	change_scene_to_file("res://scene/chapter3/chapter3_heart.tscn")
	await scene_changed
	room = current_scene as Node2D
	for frame: int in range(8):
		await process_frame
	var ui: Node = room.get_node("UI")
	if bool(ui.get("level_intro_playing")):
		await ui.level_intro_finished
	for frame: int in range(8):
		await physics_frame
	var manager: Node = room.get_node("MainlineSquad")
	# 2-8 入场对白不推进的话，房间会一直停在 cinematic，观察到的战斗永远是零。
	if str(manager.get("phase")) != "playing":
		manager.call("_finish_story")
		await process_frame
	manager.call("set_player_autoplay", true)
	var boss: Variant = room.get_node("Centurion")
	var elapsed: float = 0.0
	var sample: float = 0.0
	var result: String = "observation_limit"
	var phase_seen: Dictionary = {}
	while elapsed < 300.0:
		await physics_frame
		elapsed += room.get_physics_process_delta_time()
		if is_instance_valid(boss):
			phase_seen[str(boss.get("phase"))] = true
		if elapsed >= sample:
			var hp: Array[float] = []
			for actor: Node in manager.get("members"):
				hp.append(float(actor.get("current_hp")))
			records.append({"seconds": snappedf(elapsed, 0.1), "wave": room.get_node("WaveSpawner").get("_current_wave_index"), "boss_hp": float(boss.get("current_hp")) if is_instance_valid(boss) else 0.0, "phase": int(boss.get("phase")) if is_instance_valid(boss) else 3, "hp": hp, "supply_batch": room.get("_supply_batch")})
			sample += 10.0
		if bool(manager.get("failed")):
			result = "party_defeated"
			break
		if bool(manager.get("_combat_cleared")):
			result = "room_cleared"
			break
	var report: Dictionary = {"mode": "grown" if grown else "fresh", "forced_kills": false, "invincible_party": false, "outcome": result, "seconds": elapsed, "phases_seen": phase_seen.keys(), "samples": records}
	var file: FileAccess = FileAccess.open("res://.godot/centurion_observation_" + ("grown" if grown else "fresh") + ".json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  "))
	file.close()
	print("CENTURION_OBSERVATION_RESULT: " + JSON.stringify(report))
	paused = false
	current_scene = null
	room.queue_free()
	boss = null
	room = null
	for frame: int in range(8):
		await process_frame
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	# Fixed-fps simulation can finish before the audio mixer releases a stopped playback.
	OS.delay_msec(80)
	quit()
