## ===== 全流程自然作战观察：逐房真实战斗（AI 托管），记录同时存在敌人数与压力峰值 =====
## 运行: godot --headless --path . --script res://_tools/diagnostics/play_campaign_pacing.gd -- --speed=5 --timeout=200
## 目的：找出"杂兵堆得最凶、需要放缓小队节奏"的关卡与波次；只读观察 + 记录，不改数值。
## 说明：走的就是正式链（dev_menu.LEVELS 的顺序），每间战斗房按真实波次打到清场/团灭/超时；
##       奖励房按固定顺序领取一项成长（模拟一次正常推关的成长曲线），团灭后恢复满状态继续下一房。
extends SceneTree

## 正式链（与 dev_menu.LEVELS 一致），reward = 奖励房（进房选一项后直接过）。
const CHAIN: Array[Dictionary] = [
	{"name": "0-0", "path": "res://scene/floor1/floor1_0.tscn", "kind": "combat"},
	{"name": "0-1", "path": "res://scene/floor1/floor1_1.tscn", "kind": "combat"},
	{"name": "0-2", "path": "res://scene/floor1/floor1_2.tscn", "kind": "combat"},
	{"name": "0-3", "path": "res://scene/floor1/floor1_3.tscn", "kind": "combat"},
	{"name": "0-4", "path": "res://scene/floor1/floor1_4.tscn", "kind": "combat"},
	{"name": "R1", "path": "res://scene/floor1/floor1_reward.tscn", "kind": "reward"},
	{"name": "1-1", "path": "res://scene/floor2/floor2_street.tscn", "kind": "combat"},
	{"name": "1-2", "path": "res://scene/floor2/floor2_canal.tscn", "kind": "combat"},
	{"name": "1-3", "path": "res://scene/floor2/floor2_yard.tscn", "kind": "combat"},
	{"name": "R2", "path": "res://scene/floor2/floor2_reward1.tscn", "kind": "reward"},
	{"name": "1-4", "path": "res://scene/floor2/floor2_depot.tscn", "kind": "combat"},
	{"name": "1-5", "path": "res://scene/floor2/floor2_junction.tscn", "kind": "combat"},
	{"name": "1-6", "path": "res://scene/floor2/floor2_foundry.tscn", "kind": "combat"},
	{"name": "R3", "path": "res://scene/floor2/floor2_reward2.tscn", "kind": "reward"},
	{"name": "1-7", "path": "res://scene/floor2/floor2_arena.tscn", "kind": "combat"},
	{"name": "R4", "path": "res://scene/chapter3/chapter3_reward0.tscn", "kind": "reward"},
	{"name": "2-1", "path": "res://scene/chapter3/chapter3_sandridge.tscn", "kind": "combat"},
	{"name": "2-2", "path": "res://scene/chapter3/chapter3_quarry.tscn", "kind": "combat"},
	{"name": "2-3", "path": "res://scene/chapter3/chapter3_canyon.tscn", "kind": "combat"},
	{"name": "R5", "path": "res://scene/chapter3/chapter3_reward3a.tscn", "kind": "reward"},
	{"name": "2-4", "path": "res://scene/chapter3/chapter3_wreck.tscn", "kind": "combat"},
	{"name": "2-5", "path": "res://scene/chapter3/chapter3_watchtower.tscn", "kind": "combat"},
	{"name": "2-6", "path": "res://scene/chapter3/chapter3_pass.tscn", "kind": "combat"},
	{"name": "R6", "path": "res://scene/chapter3/chapter3_reward3b.tscn", "kind": "reward"},
	{"name": "2-7", "path": "res://scene/chapter3/chapter3_camp.tscn", "kind": "combat"},
	{"name": "2-8", "path": "res://scene/chapter3/chapter3_heart.tscn", "kind": "combat"},
]

## 每间奖励房领一项（按正常推关成长曲线铺开六个家族）。
const REWARD_ORDER: Array[String] = ["damage", "speed", "fire", "damage", "damage", "capacity"]
const SPEED_BONUS_STEP: float = 0.15
const FIRE_BONUS_STEP: float = 0.2

var _options: Dictionary = {"speed": "5", "timeout": "200", "from": "0", "to": "25", "tag": "", "stall": "90"}
var _growth: Dictionary = {"damage": 0, "speed": 0.0, "fire": 0.0, "explosion": 0, "skill": false, "shield": false}

func _initialize() -> void:
	call_deferred("_run")

func _parse_options() -> void:
	for argument: String in OS.get_cmdline_user_args():
		var pieces: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if pieces.size() == 2:
			_options[pieces[0]] = pieces[1]

## 把当前成长写进 GameState（进房前调用）。
func _apply_growth() -> void:
	var state: Node = root.get_node("GameState")
	state.set("damage_bonus", int(_growth["damage"]))
	state.set("speed_bonus", float(_growth["speed"]))
	state.set("fire_bonus", float(_growth["fire"]))
	state.set("explosion_resistance", int(_growth["explosion"]))
	state.set("skill_capacity_upgrade", bool(_growth["skill"]))
	state.set("shield_capacity_upgrade", bool(_growth["shield"]))

## 领一项奖励（模拟正常推关的成长）。
func _take_reward(step: String) -> void:
	match step:
		"damage":
			_growth["damage"] = mini(int(_growth["damage"]) + 1, 3)
		"speed":
			_growth["speed"] = float(_growth["speed"]) + SPEED_BONUS_STEP
		"fire":
			_growth["fire"] = float(_growth["fire"]) + FIRE_BONUS_STEP
		"capacity":
			_growth["skill"] = true
			_growth["shield"] = true

## 满状态（团灭后恢复再继续观察，避免整轮因为一次失败丢掉后面所有房间的数据）。
func _heal_full(room: Node) -> void:
	var manager: Node = _manager_of(room)
	if manager == null:
		## 第一章是单人房：没有队伍管理器，直接补 Player 自己的血与盾。
		## 注意 Player 的上限是**常量** `MAX_HP`（没有 max_hp 属性），要读常量表。
		var solo: Node = room.get_node_or_null("Player")
		if solo != null:
			var script: GDScript = solo.get_script() as GDScript
			var constants: Dictionary = script.get_script_constant_map() if script != null else {}
			solo.set("current_hp", float(constants.get("MAX_HP", 3)))
			solo.set("shield_cells", int(root.get_node("GameState").call("get_max_shield_cells")))
		return
	for member: Node in manager.get("members") as Array:
		member.set("is_downed", false)
		member.set("current_hp", float(member.get("max_hp")))
		member.set("shield_cells", int(root.get_node("GameState").call("get_max_shield_cells")))

## 单人房（第一章没有 MainlineSquad）也要有人打：挂一个 ai_controller 到 Player 上。
## ai_controller 每帧会把 `ai_enabled` 同步给目标，等价于"这局由 AI 托管"。
func _attach_solo_ai(room: Node) -> bool:
	var player: Node = room.get_node_or_null("Player")
	if player == null:
		return false
	var brain: Node = load("res://scene/squad/ai_controller.gd").new()
	brain.set("target_body", player)
	brain.name = "CampaignSoloAI"
	room.add_child(brain)
	return true

func _manager_of(room: Node) -> Node:
	return room.get_node_or_null("MainlineSquad")

## 推进标题与剧情，避免房间停在 cinematic。
## 注意：0-0 是教程房，会 `get_tree().paused = true` 等 ENTER——headless 里必须由测试自己解除暂停，
## 否则整个流程会停在那里（`test_floor2_flow.gd` 的 `_load_room` 用同样的办法）。
func _drain_story(room: Node) -> void:
	paused = false
	var ui: Node = room.get_node_or_null("UI")
	if ui != null:
		for frame: int in range(int(6.0 * 60.0)):
			if not bool(ui.get("level_intro_playing")):
				break
			await physics_frame
	var manager: Node = _manager_of(room)
	for attempt: int in range(6):
		if manager == null or not bool(manager.get("cinematic")):
			break
		manager.call("_finish_story")
		for frame: int in range(4):
			await physics_frame
	paused = false

func _run() -> void:
	await process_frame
	_parse_options()
	var speed: float = maxf(float(_options["speed"]), 1.0)
	Engine.physics_ticks_per_second = int(60.0 * speed)
	Engine.max_physics_steps_per_frame = int(8.0 * speed)
	Engine.time_scale = speed
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("w_bomb_unlocked", true)
	var timeout_frames: int = int(float(_options["timeout"]) * 60.0)
	var rows: Array[Dictionary] = []
	var reward_index: int = 0
	var slice_from: int = maxi(int(_options["from"]), 0)
	var slice_to: int = mini(int(_options["to"]), CHAIN.size() - 1)
	print("CAMPAIGN_SLICE from=%d to=%d" % [slice_from, slice_to])
	for chain_index: int in range(CHAIN.size()):
		if chain_index < slice_from or chain_index > slice_to:
			continue
		var entry: Dictionary = CHAIN[chain_index]
		var name: String = str(entry["name"])
		var kind: String = str(entry["kind"])
		## 剧情解锁标记：1-1 起有弑君者，2-1 起有碎骨。
		state.set("kingslayer_unlocked", name != "0-0" and name != "0-1" and name != "0-2" and name != "0-3" and name != "0-4")
		state.set("skullshatterer_unlocked", kind == "combat" and name.begins_with("2-") or name == "R4")
		_apply_growth()
		change_scene_to_file(str(entry["path"]))
		await scene_changed
		printerr("CAMPAIGN_STAGE %s loaded" % name)
		var room: Node = current_scene
		for index: int in range(10):
			await process_frame
			await physics_frame
		await _drain_story(room)
		printerr("CAMPAIGN_STAGE %s story drained paused=%s" % [name, str(paused)])
		if kind == "reward":
			if room.has_method("choose_reward"):
				room.call("choose_reward", reward_index % 4)
			_take_reward(REWARD_ORDER[reward_index % REWARD_ORDER.size()])
			reward_index += 1
			await _drain_story(room)
			rows.append({"room": name, "kind": kind, "result": "reward", "seconds": 0.0, "damage_taken": 0.0,
						 "downs": 0, "peak_enemies": 0, "peak_wave": -1, "growth": _growth.duplicate()})
			print("CAMPAIGN_ROOM: " + JSON.stringify(rows[rows.size() - 1]))
			room.queue_free()
			await process_frame
			continue
		var manager: Node = _manager_of(room)
		if manager != null:
			manager.call("set_player_autoplay", true)
		else:
			## 单人房：挂真实 ai_controller 真的打（原来只置 is_controlled=false，玩家站着不动，
			## 房间永远清不掉，第一章数据全是超时）。
			_attach_solo_ai(room)
		var spawner: Node = room.get_node_or_null("WaveSpawner")
		var gate: Node = room.get_node_or_null("LevelGate")
		## 这间房一共几波：用来把"卡在第几波"写进数据（图鉴/平衡复盘都靠它）。
		var waves_total: int = 0
		if spawner != null and spawner.get("level_config") is LevelConfig:
			waves_total = (spawner.get("level_config") as LevelConfig).waves.size()
		var members: Array = manager.get("members") as Array if manager != null else []
		if members.is_empty():
			## 单人关（0-x）：直接盯 Player 自己的 HP/护盾。
			var solo: Node = room.get_node_or_null("Player")
			if solo != null:
				members = [solo]
		var frames: int = 0
		var damage_taken: float = 0.0
		var downs: int = 0
		var peak_enemies: int = 0
		var peak_wave: int = -1
		var previous_total: float = 0.0
		var was_downed: Array[bool] = []
		for member: Node in members:
			previous_total += float(member.get("current_hp")) + float(member.get("shield_cells"))
			was_downed.append(false)
		var result: String = "timeout"
		var saw_enemies: bool = false
		## 僵局检测：连续 `stall` 秒没有掉血、没有击杀、波次也没推进 → 记 `stalled` 早退。
		## 真实战斗（打 Boss）几乎每帧都在掉血或掉怪，所以不会误判成僵局。
		var stall_limit: int = int(maxf(float(_options["stall"]), 15.0) * 60.0)
		var stall_frames: int = 0
		var last_alive: int = -1
		var last_wave: int = -1
		while frames < timeout_frames:
			await physics_frame
			frames += 1
			var total: float = 0.0
			for index: int in range(members.size()):
				var member: Node = members[index]
				total += float(member.get("current_hp")) + float(member.get("shield_cells"))
				## 单人关的 Player 没有 is_downed，用 HP 判定，避免 bool(null) 抛错。
				var raw_downed: Variant = member.get("is_downed")
				var downed: bool = raw_downed if raw_downed is bool else float(member.get("current_hp")) <= 0.0
				if downed and not was_downed[index]:
					downs += 1
				was_downed[index] = downed
			var took_damage: bool = total < previous_total
			if took_damage:
				damage_taken += previous_total - total
			previous_total = total
			var alive: int = 0
			for node: Node in get_nodes_in_group(&"enemy"):
				if node.get("is_dead") != true:
					alive += 1
			if alive > 0:
				saw_enemies = true
			if alive > peak_enemies:
				peak_enemies = alive
				peak_wave = int(spawner.call("get_current_wave_index")) if spawner != null else -1
			var wave_now: int = int(spawner.call("get_current_wave_index")) if spawner != null else -1
			if took_damage or alive != last_alive or wave_now != last_wave:
				stall_frames = 0
			else:
				stall_frames += 1
			last_alive = alive
			last_wave = wave_now
			if manager != null and manager.get("failed") is bool and bool(manager.get("failed")):
				result = "defeat"
				break
			## 单人房没有 manager.failed：Player 血量见底就是这局打没了。
			if manager == null and not members.is_empty() and is_instance_valid(members[0]) and float(members[0].get("current_hp")) <= 0.0:
				result = "defeat"
				break
			if gate != null and gate.get("gate_active") is bool and bool(gate.get("gate_active")):
				result = "cleared"
				break
			## 兜底判清：末波已开始且场上再无敌人（有些房间的开闸要等剧情演出/走进出口，
			## 只看 gate_active 会把打通的房间记成超时）。
			if waves_total > 0 and saw_enemies and alive == 0 and int(spawner.call("get_current_wave_index")) + 1 >= waves_total:
				result = "cleared"
				break
			if stall_frames >= stall_limit:
				result = "stalled"
				break
		var waves_reached: int = int(spawner.call("get_current_wave_index")) + 1 if spawner != null else 0
		if result == "timeout" or result == "stalled":
			## 没打通：把场上残留的敌人打出来，才能分清是"打不动"还是"AI 卡住/够不着"。
			var leftovers: Array[String] = []
			for node: Node in get_nodes_in_group(&"enemy"):
				if node.get("is_dead") == true:
					continue
				var body: Node2D = node as Node2D
				leftovers.append("%s@%s hp=%s" % [node.name, str(body.global_position.round()) if body != null else "?",
													str(node.get("current_hp"))])
			printerr("CAMPAIGN_LEFTOVER %s n=%d %s | player=%s" % [name, leftovers.size(),
				", ".join(leftovers).substr(0, 400),
				str((room.get_node_or_null("Player") as Node2D).global_position.round()) if room.get_node_or_null("Player") != null else "?"])
		var row: Dictionary = {"room": name, "kind": kind, "result": result, "seconds": float(frames) / 60.0,
							   "damage_taken": damage_taken, "downs": downs, "peak_enemies": peak_enemies,
							   "peak_wave": peak_wave, "waves_total": waves_total, "waves_reached": waves_reached,
							   "growth": _growth.duplicate()}
		rows.append(row)
		print("CAMPAIGN_ROOM: " + JSON.stringify(row))
		if result == "defeat":
			_heal_full(room)
		room.queue_free()
		await process_frame
		await physics_frame
	var tag: String = str(_options["tag"])
	var stem: String = tag if not tag.is_empty() else "%d_%d" % [slice_from, slice_to]
	var file: FileAccess = FileAccess.open("res://.godot/campaign_pacing_%s.json" % stem, FileAccess.WRITE)
	file.store_string(JSON.stringify({"rooms": rows, "time_scale": speed, "timeout": float(_options["timeout"]),
									  "tag": stem, "from": slice_from, "to": slice_to,
									  "growth_final": _growth.duplicate()}, "\t"))
	file.close()
	print("CAMPAIGN_PACING_TABLE room result seconds damage downs peak_enemies peak_wave waves")
	for row: Dictionary in rows:
		print("%-6s %-8s %7.1f %7.1f %3d %4d %3d %d/%d" % [str(row["room"]), str(row["result"]), float(row["seconds"]),
			float(row["damage_taken"]), int(row["downs"]), int(row["peak_enemies"]), int(row["peak_wave"]),
			int(row.get("waves_reached", 0)), int(row.get("waves_total", 0))])
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	await create_timer(0.4, true, false, true).timeout
	print("CAMPAIGN_PACING_COMPLETE: rooms=%d" % rows.size())
	quit(0)
