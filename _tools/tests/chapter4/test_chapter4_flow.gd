## ===== 第四章跨房集成：真实出口、重试快照与安全占位 =====
extends SceneTree
const ROOM_PATH: String = "res://scene/chapter4/chapter4_room.tscn"
const FLOOR5_START: String = "res://scene/chapter5/chapter5_start.tscn"
var _checks: int = 0 ## 跨房行为断言数量。
var _failures: int = 0 ## 任一断言失败返回非零。
var _state: Node = null ## autoload就绪后动态获取，避免脚本预编译依赖。
var _physical_entries: int = 0 ## 真正Area2D回调次数，不能用直接调用代替。

## 先让autoload完成初始化。
func _initialize() -> void:
	_run.call_deferred()

## 错误记录不中断其余独立检查。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CH4_FLOW_FAIL: " + label)

## Advance actual dialogue one line through its production completion callback.
func _advance_dialogues(node: Node) -> void:
	if node is SquadDialogue and bool(node.get("_playing")):
		node.call("_process", 30.0)
	for child: Node in node.get_children():
		_advance_dialogues(child)

## Pump real frames and wall-clock UI without editing story ownership or seen flags.
func _pump() -> void:
	if current_scene != null:
		_advance_dialogues(current_scene)
	await create_timer(0.02, true, false, true).timeout

## Wait for real title and dialogue completion before freezing the settled battlefield.
func _settle() -> Node2D:
	for index: int in range(12):
		await _pump()
	var deadline_ms: int = Time.get_ticks_msec() + 6000
	while Time.get_ticks_msec() < deadline_ms:
		var room: Node2D = current_scene as Node2D
		if room != null:
			var squad: Node = room.get_node_or_null("MainlineSquad")
			var ui: Node = room.get_node_or_null("UI")
			if squad != null and not bool(squad.get("cinematic")) and (ui == null or not bool(ui.get("level_intro_playing"))) and not room.has_node("CampaignDialogue"):
				room.process_mode = Node.PROCESS_MODE_DISABLED
				return room
		await _pump()
	_check(false, "actual entry title and dialogue settle within six real seconds")
	return current_scene as Node2D

## Wait for actual clear banner, dialogue and loot readiness before exercising an exit.
func _wait_clear_presentation(room: Node, tier: String) -> bool:
	## Boss要播完整段撤退对白，等待时间比普通房长。
	var deadline_ms: int = Time.get_ticks_msec() + (20000 if tier == "boss" else 6000)
	while is_instance_valid(room) and Time.get_ticks_msec() < deadline_ms:
		await _pump()
		var loot: Node = room.get("loot_ui")
		var squad: Node = room.get_node("MainlineSquad")
		if room.has_node("MissionComplete") or room.has_node("CampaignDialogue") or bool(squad.get("cinematic")) or (loot != null and bool(loot.get("presentation_busy"))):
			continue
		if tier == "boss":
			## 撤退对白期间搜刮锁可能已解开，要等中央蓝门真正开放。
			if str(room.get_node("Chapter4Finale").get("phase")) == "gate":
				return true
			continue
		## 奖励房要开宝箱才生成搜刮，到这里已无需等待。
		if tier in ["normal", "hard", "extreme", "hidden"]:
			if loot == null or str(loot.get("phase")) != "list" or not paused:
				continue
			var panel: Control = loot.get("_panel") as Control
			if panel == null or not panel.is_visible_in_tree():
				continue
		return true
	return false

## 终局换房后旧Boss房已释放，只读当前场景。
func _on_floor_five() -> bool:
	return current_scene != null and current_scene.scene_file_path == FLOOR5_START

## Exercise the real central Area2D, real two-second fade and final dialogue.
func _finish_finale(room: Node) -> void:
	var finale: Node = room.get_node("Chapter4Finale")
	var deadline: int = Time.get_ticks_msec() + 6000
	while str(finale.get("phase")) != "gate" and Time.get_ticks_msec() < deadline:
		await _pump()
	_check(str(finale.get("phase")) == "gate" and not paused, "Boss outro opens central gate without pausing the world")
	_check(int(room.get_node("UI").get("_game_state")) != 4, "Boss outro does not show obsolete VICTORY")
	var entrance: Area2D = room.get_node("FinaleEntrance") as Area2D
	var squad: Node = room.get_node("MainlineSquad")
	var members: Array = squad.get("members")
	var main: Node2D = members[int(squad.get("controlled_index"))] as Node2D
	var entries: Array[int] = [0]
	entrance.body_entered.connect(func(body: Node) -> void:
		if body == main:
			entries[0] += 1)
	entrance.process_mode = Node.PROCESS_MODE_ALWAYS
	main.process_mode = Node.PROCESS_MODE_ALWAYS
	main.set_physics_process(false)
	main.global_position = entrance.global_position + Vector2(0, 100)
	await physics_frame
	await physics_frame
	var entered_ms: int = Time.get_ticks_msec()
	main.global_position = entrance.global_position
	deadline = Time.get_ticks_msec() + 8000
	while not _on_floor_five() and Time.get_ticks_msec() < deadline:
		await _pump()
	_check(entries[0] == 1, "Actual controlled body entered central Area2D exactly once")
	_check(_on_floor_five() and Time.get_ticks_msec() - entered_ms >= 1950, "Real two-second fade and Misha dialogue reach floor five start")

## 在真实碰撞回调中再次请求提交，验证逻辑锁立即生效而形状延迟停用。
func _record_physical_entry(body: Node, gate: Node) -> void:
	_physical_entries += 1
	gate.call("_try_transition", body)

## 一条完整路线通过真实物理出口切换，期间实际重载一次房间。
func _run() -> void:
	Engine.time_scale = 8.0
	_state = root.get_node("GameState")
	_state.reset_run()
	_state.damage_bonus = 2
	var route: RefCounted = load("res://scene/chapter4/chapter4_route.gd").new()
	route.call("start", 731)
	_state.chapter4_route_state = route.call("capture")
	_state.current_level_index = 27
	_check(change_scene_to_file(ROOM_PATH) == OK, "real entry scene loads")
	var room: Node2D = await _settle()
	for depth: int in range(9):
		_check(room != null, "actual room exists at depth %d" % depth)
		print("CH4_FLOW_ROOM depth=",depth," phase=",room.get_node("MainlineSquad").get("phase")," members=",room.get_node("MainlineSquad").get("members").size())
		var current_route: RefCounted = room.get("route")
		_check(room.scene_file_path == str(current_route.call("current_room")["scene_path"]), "route loads exact authored scene")
		_check(int(current_route.get("depth")) == depth, "real room advances exactly one route step")
		_check(int(_state.current_level_index) == 27 + depth, "real progression index agrees with route")
		var squad: Node = room.get_node("MainlineSquad")
		var members: Array = squad.get("members")
		_check(members.size() == 3 and not bool(squad.get("cinematic")), "three live roles are ready for input")
		var main: Node2D = members[int(squad.get("controlled_index"))] as Node2D
		var battle: Node = room.get_node("WaveSpawner")
		var descriptor: Dictionary = room.get("descriptor")
		var tier: String = str(descriptor["tier"])
		if depth == 3:
			var saved_route: Dictionary = current_route.call("capture")
			var saved_choices: Array = current_route.call("choices")
			_state.restore_room_checkpoint()
			_check(reload_current_scene() == OK, "real retry reload accepted")
			room = await _settle()
			current_route = room.get("route")
			_check(current_route.call("capture") == saved_route, "retry keeps exact seed and visited IDs")
			_check(current_route.call("choices") == saved_choices, "retry keeps exact branch options")
			squad = room.get_node("MainlineSquad")
			members = squad.get("members")
			main = members[int(squad.get("controlled_index"))] as Node2D
			battle = room.get_node("WaveSpawner")
		if tier == "event":
			_check(not bool(battle.get("enabled")), "event never runs fake combat")
			if str(descriptor["id"]) == "event_dispute":
				_check(not bool(room.get("room_cleared")), "unresolved dispute keeps exits locked")
			room.call("_on_room_completed", "event")
		elif tier == "reward":
			_check(not bool(battle.get("enabled")) and not bool(battle.get("completed")), "supplies do not run fake combat")
			_check(bool(room.get("room_cleared")), "supplies immediately unlock exits")
		else:
			main.set("current_hp", 2.0)
			for wave: int in range(9):
				if bool(battle.get("completed")):
					break
				battle.call("force_complete_current_wave")
		var clear_ready: bool = await _wait_clear_presentation(room, tier)
		_check(clear_ready, "clear presentation and real loot or central gate are ready in time")
		if room.get("loot_ui") != null:
			room.get("loot_ui").call("close_loot")
		_check(bool(room.get("room_cleared")), "completed room opens exits")
		if tier == "boss":
			_check(depth == 8 and current_route.call("choices").is_empty(), "Boss is terminal route room")
			await _finish_finale(room)
			_check(_on_floor_five(), "final Boss room continues into floor five")
			paused = false
			room = current_scene as Node2D
			break
		var options: Array = current_route.call("choices")
		var branch: int = 1 if options.size() == 2 else 0
		var option: Dictionary = options[branch]
		var gates: Array = room.get("exits")
		var gate: Node = gates[branch]
		_check(bool(gate.get("gate_active")), "selected branch beacon is active")
		var ai_body: Node = members[(int(squad.get("controlled_index")) + 1) % members.size()]
		gate.call("_try_transition", ai_body)
		_check(not bool(room.get("transition_started")), "AI cannot change a real scene through exit")
		var entries_before: int = _physical_entries
		gate.process_mode = Node.PROCESS_MODE_ALWAYS
		main.process_mode = Node.PROCESS_MODE_ALWAYS
		main.set_physics_process(false)
		main.global_position = (gate as Node2D).global_position + Vector2(0,-70)
		gate.body_entered.connect(_record_physical_entry.bind(gate))
		await process_frame
		await physics_frame
		await physics_frame
		_check(not bool(room.get("transition_started")), "outside actor does not submit physical exit")
		main.global_position = (gate as Node2D).global_position
		room = await _settle()
		_check(_physical_entries == entries_before + 1, "real Area2D entry safely disables both exits during physics query")
		_check(str(room.get("descriptor")["id"]) == str(option["id"]), "actual destination matches chosen right/left physical exit")
		_check(int(_state.damage_bonus) == 2, "run growth persists through each actual branch transition")
		_check(_state.chapter4_route_state["visited"].size() == depth + 2, "double enter cannot duplicate route advancement")
	_check(_checks > 100, "complete nine-room scenario executed")
	_check(_physical_entries == 8, "all eight transitions used actual physics entry callbacks")
	room.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("CHAPTER4_FLOW_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
