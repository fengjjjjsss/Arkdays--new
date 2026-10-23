## ===== 标题锁与章首教学：真实房间、真实输入及出口 =====
extends "res://_tools/tests/support/test_harness.gd"

## 等autoload进入树后运行。
func _initialize() -> void:
	_run.call_deferred()

## 收集失败并保留后续断言。
## 生成真实新按下键位，避免直接改主控与阵型状态。
func press(code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await create_timer(0.08, true, false, true).timeout
	event = event.duplicate() as InputEventKey
	event.pressed = false
	Input.parse_input_event(event)
	await create_timer(0.08, true, false, true).timeout

## 推进真实对白，不覆盖剧情状态标记。
func dialogues(node: Node) -> void:
	if node is SquadDialogue and bool(node.get("_playing")):
		node.call("_process", 100.0)
	for child: Node in node.get_children():
		dialogues(child)

## 等真实标题淡出及对白结算。
func settle() -> void:
	var deadline: int = Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		dialogues(current_scene)
		var hud: Node = current_scene.get_node_or_null("UI")
		var squad: Node = current_scene.get_node_or_null("MainlineSquad")
		if (hud == null or not bool(hud.get("level_intro_playing")) ) and (squad == null or not bool(squad.get("cinematic"))) and current_scene.get_node_or_null("CampaignDialogue") == null:
			await process_frame
			return
		await create_timer(0.02, true, false, true).timeout
	check(false, "entry timeout " + current_scene.scene_file_path)

## 从真实角色数组找碎骨。
func skull() -> Node2D:
	for actor: Node2D in current_scene.get_node("MainlineSquad").get("members"):
		if str(actor.get("role_id")) == "skullshatterer":
			return actor
	return null

## 多层标题期间禁止移动、射击、切人、阵型、B面板，完全消失后恢复。
func title_case(path: String) -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	check(change_scene_to_file(path) == OK, "load " + path)
	await scene_changed
	for frame: int in range(8):
		await process_frame
	var room: Node = current_scene
	var hud: Node = room.get_node("UI")
	check(bool(hud.get("level_intro_playing")), "actual title is playing " + path)
	var actor: Node2D = room.get_node("Player") as Node2D
	var origin: Vector2 = actor.global_position
	var initial_shots: int = _bullet_count(room)
	var squad: Node = room.get_node_or_null("MainlineSquad")
	var initial_control: int = int(squad.get("controlled_index")) if squad != null else 0
	var formation: String = str(squad.get("formation")) if squad != null else ""
	Input.action_press("move_right")
	Input.action_press("shoot_up")
	await press(KEY_Q)
	await press(KEY_F)
	await press(KEY_B)
	for frame: int in range(12):
		await physics_frame
	check(actor.global_position.is_equal_approx(origin), "title blocks real movement")
	check(room.process_mode == Node.PROCESS_MODE_DISABLED, "title freezes room")
	check(not bool(root.get_node("CharacterPanel").call("is_open")), "title blocks B")
	if squad != null:
		check(int(squad.get("controlled_index")) == initial_control and str(squad.get("formation")) == formation, "title blocks Q/F")
	check(_bullet_count(room) == initial_shots, "title blocks actual bullet creation")
	Input.action_release("move_right")
	Input.action_release("shoot_up")
	await settle()
	check(not bool(hud.get("level_intro_playing")) and room.process_mode != Node.PROCESS_MODE_DISABLED, "title naturally ends")
	# Pause and resume after the title must not leave control permanently disabled.
	hud.call("_pause_game")
	check(paused, "pause works")
	hud.call("_resume_game")
	check(not paused, "resume works")

## 用真实移动与Area2D碰撞过门，等待场景实际装载；不直接调用过门函数。
func walk_exit(blocked_entry: bool = false) -> void:
	var room: Node = current_scene
	var gate: Node2D = room.get_node("LevelGate") as Node2D
	var destination: String = str(gate.get("next_level_path"))
	var squad: Node = room.get_node_or_null("MainlineSquad")
	var actor: Node2D = room.get_node("Player") as Node2D
	if squad != null:
		actor = squad.get("members")[int(squad.get("controlled_index"))] as Node2D
	## 第三层章首把补给遗物列在搜刮页：等搜刮展开后关闭，不领取也可离开。
	var flow: Node = room.get_node_or_null("EarlyFloorFlow")
	var loot_ui: Node = flow.get("loot_ui") as Node if flow != null else null
	if loot_ui != null and bool(room.get("reward_room")):
		for frame: int in range(30):
			await process_frame
			if str(loot_ui.get("phase")) != "closed":
				loot_ui.call("close_loot")
				break
	if destination.ends_with("chapter4_room.tscn"):
		var route: Chapter4Route = Chapter4Route.new()
		check(route.restore(root.get_node("GameState").get("chapter4_route_state")), "fourth exit route restores")
		destination = str(route.current_room()["scene_path"])
	if blocked_entry:
		squad.set("cinematic", true)
		actor.global_position = gate.global_position
		for frame: int in range(6):
			await physics_frame
		check(current_scene == room, "cinematic blocks overlapping controlled member")
		squad.set("cinematic", false)
	else:
		actor.global_position = gate.global_position - Vector2(40, 0)
		await physics_frame
		Input.action_press("move_right")
	var deadline: int = Time.get_ticks_msec() + 6000
	while is_instance_valid(room) and current_scene == room and Time.get_ticks_msec() < deadline:
		await physics_frame
	Input.action_release("move_right")
	while (current_scene == null or bool(root.get_node("RoomFade").get("busy"))) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(current_scene != null and current_scene.scene_file_path == destination, "physical exit reaches " + destination)

## 四层标题与二三四层章首的实际教学/地图接线。
func _run() -> void:
	root.get_node("RoomFade").set("force_fade", true)
	await _test_tutorial_title()
	await title_case("res://scene/floor1/floor1_0.tscn")
	await title_case("res://scene/floor2/floor2_street.tscn")
	await title_case("res://scene/chapter3/chapter3_canyon.tscn")
	await title_case("res://scene/chapter4/chapter4_normal_1.tscn")
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	check(change_scene_to_file("res://scene/floor2/floor2_start.tscn") == OK, "second start loads")
	await scene_changed
	await settle()
	var room: Node = current_scene
	check(str(room.get("practice_stage")) == "squad", "second start requires actual practice")
	check(bool(room.get_node("LevelGate").get("gate_active")), "can leave without Q/F")
	check(room.get_node_or_null("EarlyFloorFlow") == null, "initial room does not roll loot")
	await walk_exit(true)
	check(change_scene_to_file("res://scene/floor2/floor2_start.tscn") == OK, "reload optional squad practice")
	await scene_changed
	await settle()
	room = current_scene
	var original_route: Dictionary = state.get("early_floor_route_state").duplicate(true)
	await press(KEY_Q)
	await press(KEY_F)
	await process_frame
	check(state.get("early_floor_route_state") == original_route, "practice does not reroll the prepared route")
	check(str(room.get("practice_stage")) == "done" and bool(room.get_node("LevelGate").get("gate_active")), "Q/F completes initial room")
	var entry_route: EarlyFloorRoute = EarlyFloorRoute.new()
	check(entry_route.restore(state.get("early_floor_route_state")), "second initial prepares replayable route")
	check(str(room.get_node("LevelGate").get("next_level_path")) == str(entry_route.current_room()["scene_path"]) and str(entry_route.current_room()["tier"]) == "normal", "second initial links seeded random normal combat")
	await walk_exit()
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	check(change_scene_to_file("res://scene/chapter3/chapter3_reward0.tscn") == OK, "third initial loads")
	await scene_changed
	await settle()
	room = current_scene
	check(str(room.get("practice_stage")) == "mount", "third initial reaches mount practice")
	check(bool(room.get_node("LevelGate").get("gate_active")), "third initial can leave without mounting")
	check(bool(room.get("_reward_done")), "existing initial relic preserved")
	await walk_exit()
	check(change_scene_to_file("res://scene/chapter3/chapter3_reward0.tscn") == OK, "reload optional platform practice")
	await scene_changed
	await settle()
	room = current_scene
	var actor: Node2D = skull()
	check(actor != null, "skull recruited")
	for step: int in range(3):
		if bool(actor.get("is_controlled")):
			break
		await press(KEY_Q)
	var platform: Node2D = room.get_node("PracticePlatform") as Node2D
	actor.global_position = platform.global_position + Vector2(0, 30)
	await physics_frame
	await press(KEY_SPACE)
	await physics_frame
	check(bool(actor.get("is_elevated")) and str(room.get("practice_stage")) == "dismount", "real space mounts actual platform")
	check(bool(room.get_node("LevelGate").get("gate_active")), "mount practice does not close the exit")
	var deadline: int = Time.get_ticks_msec() + 11000
	while (float(actor.get("mount_cooldown")) > 0.0 or float(actor.get("_transition_left")) > 0.0) and Time.get_ticks_msec() < deadline:
		await create_timer(0.02, true, false, true).timeout
	await press(KEY_SPACE)
	await create_timer(0.4, true, false, true).timeout
	check(not bool(actor.get("is_elevated")) and str(room.get("practice_stage")) == "done", "real space dismount completes practice")
	check(bool(room.get_node("LevelGate").get("gate_active")), "third exit remains open after practice")
	await walk_exit()
	var before: Dictionary = state.get("collectibles").duplicate(true)
	check(change_scene_to_file("res://scene/chapter4/chapter4_room.tscn") == OK, "fourth route entry loads")
	# Entry wrapper defers its redirect; wait for the real initial scene.
	deadline = Time.get_ticks_msec() + 6000
	while (current_scene == null or not current_scene.scene_file_path.ends_with("chapter4_start.tscn")) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(current_scene.scene_file_path.ends_with("chapter4_start.tscn"), "fresh fourth route enters initial room")
	await settle()
	room = current_scene
	check(bool(room.get_node("LevelGate").get("gate_active")), "fourth story opens initial exit")
	check(not (state.get("chapter4_route_state") as Dictionary).is_empty(), "fourth original ten-room route prepared")
	check(state.get("collectibles") == before, "new initial room grants no extra relic")
	check(bool(state.get("campaign_dialogue_seen").get("chapter4_intro", false)), "fourth intro completed in initial room")
	await walk_exit()
	state.call("reset_run")
	check(change_scene_to_file("res://scene/floor2/floor2_start.tscn") == OK, "solo second start loads")
	await scene_changed
	await settle()
	check(current_scene.get_node_or_null("MainlineSquad") == null and str(current_scene.get("practice_stage")) == "done", "solo second start skips unavailable squad practice")
	await walk_exit()
	current_scene.queue_free()
	current_scene = null
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("FLOOR_START checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 第一层独立教程没有共用UI，单独验证标题、对白与恢复；开屏已移到独立开始界面，
## 进入初始房不再停在"按 ENTER 开始"。
func _test_tutorial_title() -> void:
	root.get_node("GameState").call("reset_run")
	check(change_scene_to_file("res://scene/tutorial.tscn") == OK, "first initial loads")
	await scene_changed
	for frame: int in range(4):
		await physics_frame
	check(not paused and current_scene.find_child("PauseScreen", false, false) != null, "first initial starts directly without old start screen")
	var room: Node = current_scene
	var actor: Node2D = room.get_node("Player") as Node2D
	var origin: Vector2 = actor.global_position
	check(bool(room.get("_intro_playing")) and actor.process_mode == Node.PROCESS_MODE_DISABLED, "tutorial title locks actor")
	Input.action_press("move_right")
	Input.action_press("shoot_up")
	root.get_node("CharacterPanel").call("_open")
	for frame: int in range(12):
		await physics_frame
	check(actor.global_position.is_equal_approx(origin), "tutorial title blocks movement")
	check(not bool(root.get_node("CharacterPanel").call("is_open")), "tutorial title blocks B")
	Input.action_release("move_right")
	Input.action_release("shoot_up")
	var deadline: int = Time.get_ticks_msec() + 9000
	while bool(room.get("_intro_playing")) and Time.get_ticks_msec() < deadline:
		dialogues(room)
		await create_timer(0.02, true, false, true).timeout
	check(not bool(room.get("_intro_playing")), "first initial story completes after title")
	check(bool(root.get_node("GameState").get("campaign_dialogue_seen").get("floor1_intro", false)), "first initial actual story seen")
	Input.action_press("move_right")
	await create_timer(0.2, true, false, true).timeout
	Input.action_release("move_right")
	check(actor.global_position.distance_to(origin) > 1.0, "first initial control restores")

## 直接统计真实子弹实体，避免依赖不存在的分组而虚假通过。
func _bullet_count(room: Node) -> int:
	var count: int = 0
	for node: Node in room.find_children("*", "", true, false):
		if node.get_script() == load("res://scene/combat/bullet.gd"):
			count += 1
	return count
