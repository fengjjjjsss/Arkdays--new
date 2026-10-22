## ===== Actual chapter three flow and separately reported live AI probes =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _gs: Node
var _room: Node2D
var _manager: Node
var _rooms: Array = []
var _live: bool = false
var _seen: Dictionary = {}
var _kills: int = 0
var _live_results: Array = []
var _observe_seconds: float = 60.0 ## Requested natural combat observation limit.

## Defer until real autoloads are initialized.
func _initialize() -> void:
	call_deferred("_run")

## Preserve every assertion failure in both output and process status.
func _check(value: bool, message: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CHAPTER3_FLOW_FAIL: " + message)

## Wait for actual scene initialization and the normal chapter title sequence.
func _enter(path: String) -> void:
	paused = false
	var error: Error = change_scene_to_file(path)
	_check(error == OK, "engine loads " + path)
	await scene_changed
	await _settle()

## Finish normal deferred initialization; do not emit title completion by hand.
func _settle() -> void:
	_room = current_scene as Node2D
	for frame: int in range(8):
		await process_frame
	var ui: Node = _room.get_node("UI")
	if bool(ui.get("level_intro_playing")):
		await ui.level_intro_finished
	for frame: int in range(8):
		await physics_frame
	_manager = _room.get_node_or_null("MainlineSquad")
	_check(_manager != null, "real mainline squad installed")

## Freeze active combat for flow assertions; this mode explicitly force-clears waves.
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	_room.get_node("WaveSpawner").set_process(false)
	_manager.set_process(false)
	_manager.set_physics_process(false)
	for actor: Node in _manager.get("members"):
		actor.set_physics_process(false)
	for ai: Node in _manager.get("_ais"):
		ai.set_physics_process(false)
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.set_physics_process(false)

## Validate authored garrison ownership and close camera following after a control switch.
func _inspect(room: Dictionary) -> void:
	var members: Array = _manager.get("members")
	_check(members.size() == 3, str(room["id"]) + " has three squad members")
	var camera: Camera2D = _manager.get("_camera") as Camera2D
	_check(camera != null and camera.zoom.is_equal_approx(Vector2(2.25, 2.25)), "chapter camera uses close gameplay zoom")
	if camera != null:
		_manager.call("switch_control")
		_manager.call("_update_camera", 0.2) if _manager.has_method("_update_camera") else _manager.call("_physics_process", 0.0)
		_check(camera.global_position.is_equal_approx((members[int(_manager.get("controlled_index"))] as Node2D).global_position), "switching squad control follows new leader")
		_manager.set("controlled_index", 0)
		_manager.call("_select_member", 0)
	var expected: Array = room.get("initial_guards", [])
	var guards: Array[Node] = get_nodes_in_group(&"initial_guard")
	_check(guards.size() == expected.size(), str(room["id"]) + " authored garrison count")
	var spawner: Node = _room.get_node("WaveSpawner")
	for index: int in range(expected.size()):
		var entry: Dictionary = expected[index]
		var guard: Node = _room.get_node_or_null("InitialGuard%d" % (index + 1))
		var platform: Node = _room.get_node_or_null(str(entry["platform"]))
		_check(guard != null and platform != null, "garrison and designated platform exist")
		if guard == null or platform == null:
			continue
		var occupant: WeakRef = platform.get("occupant") as WeakRef
		_check(occupant != null and occupant.get_ref() == guard and bool(guard.get("on_platform")), "garrison really owns its platform")
		_check((spawner.get("_alive_enemies") as Array).count(guard) == 1, "garrison registered exactly once")
		_check((guard as Node2D).global_position.is_equal_approx((platform as Node2D).global_position), "garrison positioned on platform")

## Set and later verify a non-full role inventory to test genuine carry across the gate.
func _set_inventory() -> void:
	for actor: Node in _manager.get("members"):
		if str(actor.get("role_id")) == "w":
			actor.set("bomb_cells", 1)
			actor.set("bomb_recharge_left", 6.0)
		elif str(actor.get("role_id")) == "kingslayer":
			actor.set("dodge_charges", 1)
			actor.set("recharge_elapsed", 0.0)
		else:
			actor.set("grenade_charges", 1)
			actor.set("grenade_recharge", 0.0)
		actor.set("shield_cells", 1)

## Read restored role state, rather than checking only the saved dictionary.
func _check_inventory() -> void:
	for actor: Node in _manager.get("members"):
		var role: String = str(actor.get("role_id"))
		var property: String = "bomb_cells" if role == "w" else "dodge_charges" if role == "kingslayer" else "grenade_charges"
		_check(int(actor.get(property)) == 1, role + " inventory survives actual gate transition")
		_check(int(actor.get("shield_cells")) == 1, role + " shield survives actual gate transition")

## 入场剧情（2-1 开场、2-8 与百夫长对峙）在强制清波模式下直接推进完成，不等对白时长。
func _advance_story() -> void:
	for attempt: int in range(4):
		if str(_manager.get("phase")) == "playing":
			return
		_manager.call("_finish_story")
		await process_frame
		await physics_frame

## Traverse all ten real scenes through their actual shared gate after forced wave clear.
func _flow() -> void:
	print("CHAPTER3_FLOW_MODE: forced wave clear, not a balance test")
	_gs.call("reset_run")
	await _enter(str((_rooms[0] as Dictionary)["scene"]))
	for index: int in range(_rooms.size()):
		var room: Dictionary = _rooms[index]
		_check(_room.scene_file_path == str(room["scene"]), "actual arrival " + str(room["id"]))
		await _advance_story()
		_freeze()
		if index > 0:
			_check_inventory()
		_inspect(room)
		var gate: Node = _room.get_node("LevelGate")
		var next: String = str((_rooms[index + 1] as Dictionary)["scene"]) if index + 1 < _rooms.size() else ""
		_check(str(gate.get("next_level_path")) == next, "exact chapter chain " + str(room["id"]))
		var spawner: Node = _room.get_node("WaveSpawner")
		if bool(_room.get("reward_room")):
			_check(not bool(gate.get("gate_active")), "reward gate locked before choice")
			_check(not bool(spawner.get("enabled")), "reward room has no waves")
			var panel: Node = _room.get_node("UI/RewardPool")
			_check(panel != null and panel.find_children("*", "Button", true, false).size() >= 3,
				"chapter reward shows a real pool panel")
			var owned_before: int = (_gs.call("owned_effect_ids") as Array).size()
			for step: int in range(6):
				if bool(_room.get("_reward_done")):
					break
				_room.call("choose_pool_index", 0)
				await process_frame
			_check((_gs.call("owned_effect_ids") as Array).size() > owned_before,
				"actual pool choices grant per-role effect entries")
			_check(bool(gate.get("gate_active")), "领完全部池子后开出口")
		else:
			var config: Resource = spawner.get("level_config") as Resource
			_check((config.get("waves") as Array).size() == (room.get("waves", []) as Array).size(), "authored wave count matches runtime")
			for wave: int in range((config.get("waves") as Array).size() + 1):
				if int(spawner.get("_current_wave_index")) >= (config.get("waves") as Array).size():
					break
				spawner.call("force_complete_current_wave")
				await process_frame
			if str(room["id"]) == "heart":
				_check(not bool(_manager.get("_combat_cleared")), "ordinary clear only unlocks resident boss")
				var boss: Node = _room.get_node("Centurion")
				boss.call("_take_damage", 999.0)
				boss.call("_step_platform_waves", 5.6, true)
				boss.call("_take_damage", 999.0)
				_room.call("_process", 34.0)
				for enemy: Node in (spawner.get("_alive_enemies") as Array).duplicate():
					enemy.queue_free()
				for frame: int in range(4):
					await process_frame
				_room.call("_process", 0.01)
			_check(bool(_manager.get("_combat_cleared")), "forced final wave produces actual room-clear event")
			if index + 1 == _rooms.size():
				_check(paused, "only final room shows victory pause")
				paused = false
			else:
				_check(bool(gate.get("gate_active")) and not paused, "intermediate combat opens exit")
		_set_inventory()
		if index + 1 < _rooms.size():
			var members: Array = _manager.get("members")
			var controlled: Node2D = members[int(_manager.get("controlled_index"))] as Node2D
			controlled.global_position = (gate as Node2D).global_position
			await scene_changed
			await _settle()
	_check(not (_gs.call("owned_effect_ids") as Array).is_empty(), "chapter three reward rooms granted per-role effect entries")
	print("CHAPTER3_FLOW_PASS: checks=%d failures=%d" % [_checks, _failures])

## Count only actual live enemies and attach death observers once per real instance.
func _track_enemies() -> int:
	var alive: int = 0
	for enemy: Node in get_nodes_in_group(&"enemy"):
		if not _seen.has(enemy.get_instance_id()):
			_seen[enemy.get_instance_id()] = true
			enemy.tree_exiting.connect(_enemy_exit.bind(enemy))
		if not bool(enemy.get("is_dead")):
			alive += 1
	return alive

## Kill count is tied to actual dead enemies leaving the tree, never force clears.
func _enemy_exit(enemy: Node) -> void:
	if _live and bool(enemy.get("is_dead")):
		_kills += 1

## Observe a fresh unbuffed three-AI party for the requested simulation duration.
func _live_room(room: Dictionary) -> void:
	_live = false
	_gs.call("reset_run")
	await _enter(str(room["scene"]))
	_seen.clear()
	_kills = 0
	_live = true
	_manager.call("set_player_autoplay", true)
	var members: Array = _manager.get("members")
	var stuck: Dictionary = {}
	for actor: Node in members:
		_check(not bool(actor.get("dev_invincible")), "live probe has no invulnerability")
		_check(not bool(actor.get("is_controlled")), "live probe uses each actor's actual AI input")
		stuck[str(actor.get("role_id"))] = 0.0
	var elapsed: float = 0.0
	var sample_at: float = 0.0
	var samples: Array = []
	var outcome: String = "observation_limit_reached"
	while elapsed < _observe_seconds:
		await physics_frame
		var step: float = _room.get_physics_process_delta_time()
		elapsed += step
		var enemies: int = _track_enemies()
		for actor: Node in members:
			var attempt: Vector2 = actor.get("ai_move_input")
			var motion: Vector2 = actor.get("velocity")
			if enemies > 0 and not bool(actor.get("is_downed")) and attempt.length() > 0.2 and motion.length() < 3.0:
				stuck[str(actor.get("role_id"))] += step
		if elapsed >= sample_at:
			var hp: Array = []
			for actor: Node in members:
				hp.append(float(actor.get("current_hp")))
			samples.append({"seconds": snappedf(elapsed, 0.1), "alive_enemies": enemies, "spawned": _seen.size(), "kills": _kills, "hp": hp, "wave": int(_room.get_node("WaveSpawner").get("_current_wave_index"))})
			sample_at += 10.0
		if bool(_manager.get("failed")):
			outcome = "party_defeated"
			break
		if bool(_manager.get("_combat_cleared")):
			outcome = "room_cleared"
			break
	var survivors: Array = []
	for enemy: Node in get_nodes_in_group(&"enemy"):
		if bool(enemy.get("is_dead")):
			continue
		var config: Resource = enemy.get("config") as Resource
		var point: Vector2 = (enemy as Node2D).global_position
		survivors.append({"type": str(config.get("display_name")), "hp": float(enemy.get("current_hp")), "position": [snappedf(point.x, 0.1), snappedf(point.y, 0.1)], "on_platform": bool(enemy.get("on_platform"))})
	var party: Array = []
	for actor: Node in members:
		var point: Vector2 = (actor as Node2D).global_position
		party.append({"role": str(actor.get("role_id")), "hp": float(actor.get("current_hp")), "position": [snappedf(point.x, 0.1), snappedf(point.y, 0.1)], "downed": bool(actor.get("is_downed"))})
	var result: Dictionary = {"room": room["id"], "elapsed": snappedf(elapsed, 0.1), "limit_seconds": _observe_seconds, "outcome": outcome, "spawned": _seen.size(), "kills": _kills, "remaining": _track_enemies(), "movement_attempt_blocked_seconds": stuck, "samples": samples, "survivors": survivors, "party": party}
	_live_results.append(result)
	print("CHAPTER3_LIVE_RESULT: " + JSON.stringify(result))
	_live = false
	paused = false

## Run flow and/or bounded live observations under the same real game initialization.
func _run() -> void:
	await process_frame
	_gs = root.get_node("GameState")
	var design: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://docs/chapter3_design.json")) as Dictionary
	_rooms = design.get("rooms", [])
	var arguments: PackedStringArray = OS.get_cmdline_user_args()
	for argument: String in arguments:
		if argument.begins_with("seconds="):
			_observe_seconds = maxf(1.0, float(argument.trim_prefix("seconds=")))
	Engine.time_scale = 8.0 if _observe_seconds > 60.0 else 4.0
	Engine.physics_ticks_per_second = 480 if _observe_seconds > 60.0 else 240
	if not "live-only" in arguments:
		await _flow()
	if not "flow-only" in arguments:
		var selected: String = ""
		for argument: String in arguments:
			if argument.begins_with("room="):
				selected = argument.trim_prefix("room=")
		for room: Dictionary in _rooms:
			if not (room.get("waves", []) as Array).is_empty() and (selected.is_empty() or str(room["id"]) == selected):
				await _live_room(room)
	if is_instance_valid(current_scene):
		current_scene.queue_free()
	current_scene = null
	await process_frame
	var audio: Node = root.get_node("AudioManager")
	for voice: Node in audio.get_children():
		if voice is AudioStreamPlayer:
			(voice as AudioStreamPlayer).stop()
			(voice as AudioStreamPlayer).stream = null
	await create_timer(2.0).timeout
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	print("CHAPTER3_TEST_DONE: checks=%d failures=%d live_rooms=%d" % [_checks, _failures, _live_results.size()])
	quit(0 if _failures == 0 else 1)
