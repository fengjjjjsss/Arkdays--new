## ===== 2-8 黄沙之心平衡实测：四档成长 × 每档两局，满状态进场，真实AI自动作战 =====
## 运行: godot --headless --path . --script res://_tools/diagnostics/play_centurion_balance.gd -- --speed=6 --timeout=240
## 说明：只做自然观察（不强行清波、不加无敌），记录结果/时长/掉血/倒地/波次/Boss阶段，供人工判断平衡。
extends SceneTree

const ROOM: String = "res://scene/chapter3/chapter3_heart.tscn"
const WAVES_TOTAL: int = 6

## 四档成长口径（每档 7 次奖励房选择的等价配置；满血/满盾由"满状态进场"统一给，不计入成长）
const PROFILES: Array[Dictionary] = [
	{"id": "无成长", "damage": 0, "speed": 0.0, "fire": 0.0, "explosion": 0, "skill": false, "shield": false},
	{"id": "半成长", "damage": 2, "speed": 0.15, "fire": 0.2, "explosion": 0, "skill": true, "shield": false},
	{"id": "全成长队1(火力)", "damage": 3, "speed": 0.15, "fire": 0.2, "explosion": 0, "skill": true, "shield": true},
	{"id": "全成长队2(生存)", "damage": 2, "speed": 0.15, "fire": 0.2, "explosion": 1, "skill": true, "shield": true},
]

var _options: Dictionary = {"speed": "6", "timeout": "240", "runs": "2", "profiles": "all"}

func _initialize() -> void:
	call_deferred("_run")

## 解析 `--key=value` 形式的用户参数。
func _parse_options() -> void:
	for argument: String in OS.get_cmdline_user_args():
		var pieces: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if pieces.size() == 2:
			_options[pieces[0]] = pieces[1]

## 按档位写入本局成长（进场前设置，角色初始化时会读到）。
func _apply_growth(profile: Dictionary) -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("damage_bonus", int(profile["damage"]))
	state.set("speed_bonus", float(profile["speed"]))
	state.set("fire_bonus", float(profile["fire"]))
	state.set("explosion_resistance", int(profile["explosion"]))
	state.set("skill_capacity_upgrade", bool(profile["skill"]))
	state.set("shield_capacity_upgrade", bool(profile["shield"]))
	state.set("skullshatterer_unlocked", true)
	state.set("kingslayer_unlocked", true)
	state.set("w_bomb_unlocked", true)

## 跑一局：真实进入2-8、满状态、托管给AI，直到胜利/失败/超时。
func _run_episode(profile: Dictionary, run_index: int, run_seed: int) -> Dictionary:
	_apply_growth(profile)
	seed(run_seed)
	change_scene_to_file(ROOM)
	await scene_changed
	var room: Node2D = current_scene as Node2D
	for index: int in range(8):
		await process_frame
		await physics_frame
	var manager: Node = room.get_node("MainlineSquad")
	var ui: Node = room.get_node("UI")
	var spawner: Node = room.get_node("WaveSpawner")
	var boss: Node = room.get_node_or_null("Centurion")
	var members: Array = manager.get("members") as Array
	## 满状态进场：满血、满盾、非倒地
	for member: Node in members:
		member.set("is_downed", false)
		member.set("current_hp", float(member.get("max_hp")))
		member.set("shield_cells", int(root.get_node("GameState").call("get_max_shield_cells")))
		member.set("invincible_time_left", 0.0)
	manager.call("set_player_autoplay", true)
	var max_total: float = 0.0
	for member: Node in members:
		max_total += float(member.get("max_hp")) + float(root.get_node("GameState").call("get_max_shield_cells"))
	var frames: int = 0
	var timeout_frames: int = int(float(_options["timeout"]) * 60.0)
	var damage_taken: float = 0.0
	var previous_total: float = max_total
	var downs: int = 0
	var was_downed: Array[bool] = []
	for member: Node in members:
		was_downed.append(false)
	var result: String = "timeout"
	while frames < timeout_frames:
		await physics_frame
		frames += 1
		var total: float = 0.0
		for index: int in range(members.size()):
			var member: Node = members[index]
			total += float(member.get("current_hp")) + float(member.get("shield_cells"))
			var downed: bool = bool(member.get("is_downed"))
			if downed and not was_downed[index]:
				downs += 1
			was_downed[index] = downed
		if total < previous_total:
			damage_taken += previous_total - total
		previous_total = total
		if bool(manager.get("failed")):
			result = "defeat"
			break
		if int(ui.get("_game_state")) == 4:
			result = "victory"
			break
	var snapshot: Dictionary = {
		"profile": str(profile["id"]),
		"run": run_index + 1,
		"seed": run_seed,
		"result": result,
		"seconds": float(frames) / 60.0,
		"damage_taken": damage_taken,
		"downs": downs,
		"waves_cleared": maxi(int(spawner.call("get_current_wave_index")) + 1, 0),
		"waves_total": WAVES_TOTAL,
		"boss_phase": int(boss.get("phase")) if boss != null and is_instance_valid(boss) else -1,
		"boss_hp": float(boss.get("current_hp")) if boss != null and is_instance_valid(boss) else -1.0,
		"members": [],
	}
	for member: Node in members:
		(snapshot["members"] as Array).append({
			"role": str(member.get("role_id")),
			"hp": float(member.get("current_hp")),
			"shield": int(member.get("shield_cells")),
			"downed": bool(member.get("is_downed")),
		})
	print("CENTURION_EPISODE: " + JSON.stringify(snapshot))
	room.queue_free()
	await process_frame
	await physics_frame
	return snapshot

func _run() -> void:
	await process_frame
	_parse_options()
	var speed: float = maxf(float(_options["speed"]), 1.0)
	Engine.physics_ticks_per_second = int(60.0 * speed)
	Engine.max_physics_steps_per_frame = int(8.0 * speed)
	Engine.time_scale = speed
	var runs: int = int(_options["runs"])
	var wanted: String = str(_options["profiles"])
	var episodes: Array[Dictionary] = []
	for profile: Dictionary in PROFILES:
		var profile_id: String = str(profile["id"])
		## 过滤：`--profiles=` 可以写完整档位名，也可以只写公共前缀（双向 contains）。
		if wanted != "all" and not (wanted.contains(profile_id) or profile_id.contains(wanted)):
			continue
		for run_index: int in range(runs):
			episodes.append(await _run_episode(profile, run_index, 20001 + run_index * 977))
	var file: FileAccess = FileAccess.open("res://.godot/centurion_balance.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"episodes": episodes, "physics_hz": Engine.physics_ticks_per_second, "time_scale": speed}, "\t"))
	file.close()
	print("CENTURION_BALANCE_TABLE profile run result seconds damage_taken downs waves boss_phase boss_hp end_hp end_shield")
	for episode: Dictionary in episodes:
		var end_hp: String = ""
		var end_shield: String = ""
		for member: Dictionary in episode["members"] as Array:
			end_hp += "%.1f/" % float(member["hp"])
			end_shield += "%d/" % int(member["shield"])
		print("%-18s %d %-8s %6.1f %8.1f %3d %d/%d %d %6.1f %s %s" % [
			str(episode["profile"]), int(episode["run"]), str(episode["result"]), float(episode["seconds"]),
			float(episode["damage_taken"]), int(episode["downs"]), int(episode["waves_cleared"]), int(episode["waves_total"]),
			int(episode["boss_phase"]), float(episode["boss_hp"]), end_hp.trim_suffix("/"), end_shield.trim_suffix("/")])
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	await create_timer(0.4, true, false, true).timeout
	print("CENTURION_BALANCE_COMPLETE: episodes=%d" % episodes.size())
	quit(0)
