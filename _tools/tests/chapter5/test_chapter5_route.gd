## ===== 第五层十二房正式路线：保底、候选规则、重放存档、真实初始房选路与安全房/事件房/Boss占位 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_route.gd
extends "res://_tools/tests/support/test_harness.gd"

const REQUIRED: Dictionary = {"shop": 1, "reward": 1, "event": 2, "normal": 1, "extreme": 1} ## 每条完整路线至少包含。
const SAFE: Array[String] = ["shop", "reward"]
var gs: Node ## GameState单例。
var seen: Dictionary = {} ## 候选形态覆盖：三选项、同类型、两个安全房。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 注册表房间类型。
func tier_of(route: RefCounted, room_id: String) -> String:
	return str(((route.get("_rooms") as Dictionary).get(room_id, {}) as Dictionary).get("tier", ""))

## 检查一组候选：数量、互不重复、战斗/事件未走过、安全房至多两个、最早深度。
func check_options(route: RefCounted, options: Array[Dictionary]) -> void:
	var slot: int = int(route.get("depth")) + 1
	if slot == 11:
		check(options.size() == 1 and str(options[0]["id"]) == "c5_boss", "the last route room leads only to the Boss")
		return
	check(options.size() >= 2 and options.size() <= 3, "every exit offers two or three choices (depth %d got %d)" % [slot, options.size()])
	var ids: Dictionary = {}
	var tiers: Dictionary = {}
	var safe: int = 0
	for option: Dictionary in options:
		var id: String = str(option["id"])
		var tier: String = str(option["tier"])
		check(not ids.has(id), "one option set never repeats a room")
		ids[id] = true
		tiers[tier] = int(tiers.get(tier, 0)) + 1
		if tier in SAFE:
			safe += 1
		else:
			check(not (route.get("visited") as Array).has(id), "battle and event rooms never repeat on a route")
		if tier == "hard":
			check(slot >= 2, "hard maps start from depth two")
		if tier == "extreme":
			check(slot >= 4, "extreme maps start from depth four")
	check(safe <= 2, "at most two safe corners per exit set")
	if options.size() == 3:
		seen["three"] = true
	if safe == 2:
		seen["two_safe"] = true
	for tier: Variant in tiers:
		if int(tiers[tier]) > 1:
			seen["same_tier"] = true

## 随机走完多条路线：每步候选合规、重放一致，终点满足全部保底。
func route_cases() -> void:
	for route_seed: int in range(1500):
		var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
		route.call("start", route_seed * 7919 + 13)
		var picker: RandomNumberGenerator = RandomNumberGenerator.new()
		picker.seed = route_seed
		while int(route.get("depth")) < 11:
			var options: Array[Dictionary] = route.call("choices")
			check_options(route, options)
			var again: Array[Dictionary] = route.call("choices")
			check(str(again) == str(options), "choices are stable for the same route state")
			if options.is_empty():
				break
			var replay: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
			check(bool(replay.call("restore", route.call("capture"))) and str(replay.call("choices")) == str(options), "a restored snapshot offers the same choices")
			check(bool(route.call("choose", str(options[picker.randi_range(0, options.size() - 1)]["id"]))), "an offered choice is accepted")
		var counts: Dictionary = {}
		var visited: Array = route.get("visited")
		check(visited.size() == 12 and str(visited[0]) == "c5_start" and str(visited.back()) == "c5_boss", "a finished route is start + ten rooms + Boss")
		for index: int in range(1, 11):
			var tier: String = tier_of(route, str(visited[index]))
			counts[tier] = int(counts.get(tier, 0)) + 1
		for tier: String in REQUIRED:
			check(int(counts.get(tier, 0)) >= int(REQUIRED[tier]), "route %d holds at least %d %s (got %s)" % [route_seed, int(REQUIRED[tier]), tier, str(counts)])
	check(bool(seen.get("three", false)), "three-option exits occur")
	check(bool(seen.get("same_tier", false)), "an exit may offer the same type twice")
	check(bool(seen.get("two_safe", false)), "an exit may offer two safe corners")
	var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
	route.call("start", 99)
	check(not bool(route.call("choose", "c5_boss")) and not bool(route.call("choose", "c5_start")), "rooms outside the offered set are rejected")
	var bad: Dictionary = route.call("capture")
	bad["visited"] = ["c5_normal_1"]
	check(not bool(route.call("restore", bad)), "a snapshot not starting at the start room is rejected")
	bad = route.call("capture")
	bad["floor"] = 4
	check(not bool(route.call("restore", bad)), "a floor-four snapshot never restores as floor five")

## 切到真实场景，等队伍初始化完成后关闭标题与剧情锁。
func enter(path: String) -> Node2D:
	check(change_scene_to_file(path) == OK, "load " + path)
	await scene_changed
	var room: Node2D = current_scene as Node2D
	for index: int in range(12):
		await process_frame
	var manager: Node = room.get_node_or_null("MainlineSquad")
	if manager != null:
		manager.set("cinematic", false)
		manager.set("failed", false)
	var ui: Node = room.get_node_or_null("UI")
	if ui != null:
		ui.set("level_intro_playing", false)
	## 标题动画期间房间被停用；跳过动画时同样恢复，出口与物理才会响应。
	room.process_mode = Node.PROCESS_MODE_INHERIT
	for index: int in range(20):
		await process_frame
	return room

## 主控走进出口，等换到对应场景。
func walk_into(room: Node2D, gate: Node2D) -> Node2D:
	var path: String = str(gate.get("next_level_path"))
	var manager: Node = room.get_node("MainlineSquad")
	var leader: Node2D = (manager.get("members") as Array)[int(manager.get("controlled_index"))] as Node2D
	leader.global_position = gate.global_position
	for frame: int in range(300):
		if current_scene != null and current_scene != room and current_scene.scene_file_path == path:
			break
		await process_frame
	for index: int in range(20):
		await process_frame
	var next: Node2D = current_scene as Node2D
	var manager_next: Node = next.get_node_or_null("MainlineSquad")
	if manager_next != null:
		manager_next.set("cinematic", false)
	return next

## 已开启的出口与候选一一对应；三项时用上第三个出口。
func check_exits(room: Node2D, options: Array[Dictionary], label: String) -> void:
	var active: int = 0
	for name: String in ["LevelGate", "LevelGateRight", "LevelGateMid"]:
		var gate: Node = room.get_node_or_null(name)
		if gate != null and bool(gate.get("gate_active")):
			check(active < options.size() and str(gate.get("option_id")) == str(options[active]["id"]), label + " exit order matches the route choices")
			active += 1
	check(active == options.size(), label + " opens one exit per choice (%d/%d)" % [active, options.size()])

## 找一条能先进入指定类型房间的路线快照（按候选前进，命中即停）。
func route_reaching(tier: String) -> Dictionary:
	for route_seed: int in range(400):
		var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
		route.call("start", 5000 + route_seed)
		while int(route.get("depth")) < 10:
			var options: Array[Dictionary] = route.call("choices")
			var pick: String = str(options[0]["id"])
			for option: Dictionary in options:
				if str(option["tier"]) == tier:
					pick = str(option["id"])
			route.call("choose", pick)
			if tier_of(route, pick) == tier:
				return route.call("capture")
	return {}

## 初始房选路→第一间房；安全房与事件房在正式路线上开门；Boss占位确认后未完待续。
func live_cases() -> void:
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	var room: Node2D = await enter("res://scene/chapter5/chapter5_start.tscn")
	for frame: int in range(120):
		if bool(room.get_node("LevelGate").get("gate_active")):
			break
		await process_frame
	var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
	check(bool(route.call("restore", gs.get("floor5_route_state"))) and int(route.get("depth")) == 0, "start room creates the floor five route at depth zero")
	var options: Array[Dictionary] = route.call("choices")
	check_exits(room, options, "start room")
	var gate: Node2D = room.get_node("LevelGate") as Node2D
	var chosen: String = str(gate.get("option_id"))
	room = await walk_into(room, gate)
	check(str(room.get("room_id")) == chosen and not bool(room.get("standalone_preview")), "start exit enters the chosen room on the route")
	check(int(gs.get("current_level_index")) == 37 and int((gs.get("floor5_route_state") as Dictionary).get("depth", -1)) == 1, "route depth and level index advance once")
	gs.call("capture_room_checkpoint", 5.0, 0.0)
	var entry_state: Dictionary = (gs.get("floor5_route_state") as Dictionary).duplicate(true)
	gs.set("floor5_route_state", {})
	gs.call("restore_room_checkpoint")
	check(str(gs.get("floor5_route_state")) == str(entry_state), "room retry restores the floor five route snapshot")
	for tier: String in ["shop", "reward", "event"]:
		var snapshot: Dictionary = route_reaching(tier)
		check(not snapshot.is_empty(), "some route reaches a %s room" % tier)
		if snapshot.is_empty():
			continue
		gs.set("floor5_route_state", snapshot)
		var probe: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
		probe.call("restore", snapshot)
		var current: Dictionary = probe.call("current_room")
		room = await enter(str(current["scene_path"]))
		check(not bool(room.get("standalone_preview")) and str(room.get("room_id")) == str(current["id"]), tier + " room runs on the formal route")
		if tier == "shop":
			check(room.get("shop_ui") != null, "floor five shop opens its trade counter")
		if tier == "event":
			var controller: Node = room.get_node_or_null("Chapter4Event")
			check(controller != null and str(controller.get("kind")) == str(current["id"]).trim_prefix("c5_event_") and int(controller.get("chapter")) == 5, "floor five event keeps its kind and floor")
			check(not (controller.get("props") as Array).is_empty(), "floor five event builds its physical choices")
			if str(controller.get("kind")) in ["lottery", "exchange", "duel"]:
				for frame: int in range(10):
					await process_frame
		if tier == "reward":
			var loot: Node = room.get_node_or_null("Chapter4LootUI")
			for frame: int in range(60):
				if loot != null and not bool(loot.get("presentation_busy")):
					break
				await process_frame
			if loot != null:
				loot.call("close_loot")
		for frame: int in range(30):
			if bool(room.get("room_cleared")):
				break
			await process_frame
		check(bool(room.get("room_cleared")), tier + " room opens its exits")
		check_exits(room, probe.call("choices"), tier + " room")
		paused = false
	var final: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
	final.call("start", 4242)
	while int(final.get("depth")) < 11:
		final.call("choose", str((final.call("choices") as Array)[0]["id"]))
	gs.set("floor5_route_state", final.call("capture"))
	room = await enter("res://scene/chapter5/chapter5_boss.tscn")
	check(not bool(room.get("standalone_preview")) and str(room.get("room_id")) == "c5_boss", "Boss arena runs as the route's last room")
	check(Vector2i(room.get("map_size")) == Vector2i(72, 50), "Boss arena matches the floor four Boss hall size")
	var wide: Array[String] = []
	var blue: int = 0
	var red: int = 0
	for door: Node in room.get("door_list"):
		if int(door.get("door_columns")) > 3:
			wide.append(str(door.get("gate_id")))
		if bool(door.get("initial_blue")):
			blue += 1
		else:
			red += 1
	check(blue == 7 and red == 3 and wide.has("Blue6") and wide.has("Red2") and wide.size() == 2, "Boss arena has 6+1 blue and 2+1 red gates with the two wide doors (%s)" % str(wide))
	var panel: Node = room.find_child("Chapter4Placeholder", true, false)
	check(panel != null and bool((panel as CanvasItem).visible), "Boss arena shows the design placeholder")
	var buttons: Array[Node] = panel.find_children("*", "Button", true, false) if panel != null else []
	var finish: Button = null
	var tour: Button = null
	for button: Node in buttons:
		if (button as Button).text == "结束本次行动":
			finish = button as Button
		if (button as Button).text == "巡览Boss场地":
			tour = button as Button
	check(finish != null and tour != null, "placeholder offers touring and ending the run")
	if tour != null:
		tour.pressed.emit()
		check(not bool((panel as CanvasItem).visible) and room.find_child("BossTourHint", true, false) != null, "touring hides the notice and shows how to reopen it")
		var enter_key: InputEventKey = InputEventKey.new()
		enter_key.keycode = KEY_ENTER
		enter_key.pressed = true
		room.call("_input", enter_key)
		check(bool((panel as CanvasItem).visible), "Enter reopens the Boss notice")
	if finish != null:
		finish.pressed.emit()
	var ending: Node = null
	for frame: int in range(120):
		ending = room.get_node_or_null("Chapter4Finale")
		if ending != null and str(ending.get("phase")) == "continued":
			break
		await process_frame
	check(ending != null and str(ending.get("phase")) == "continued" and room.find_child("ToBeContinued", true, false) != null, "ending the Boss placeholder shows TO BE CONTINUED")

## 依次运行，退出前释放音频与暂停。
func _run() -> void:
	gs = root.get_node("GameState")
	route_cases()
	await live_cases()
	paused = false
	if current_scene != null:
		current_scene.queue_free()
	await process_frame
	gs.call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("CHAPTER5_ROUTE: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
