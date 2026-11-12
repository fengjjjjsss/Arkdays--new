## ===== 分层事件：投放、瓦片、旧快照与真实本层出口 =====
extends "res://_tools/tests/support/test_harness.gd"

## autoload初始化后运行。
func _initialize() -> void:
	_run.call_deferred()

## 不中断其余独立种子和场景。
## v3中段只含普通、难图与安全事件，Boss前只随机一张高难；旧版原样重放。
func early_routes() -> void:
	var seen: Dictionary = {}
	for floor_number: int in [2, 3]:
		var first_seen: Dictionary = {}
		var extreme_seen: Dictionary = {}
		var hard_seen: bool = false
		var repeat_shop_seen: bool = false
		for route_seed: int in range(128):
			for strategy: int in range(2):
				var route: EarlyFloorRoute = EarlyFloorRoute.new()
				route.start(floor_number, route_seed)
				var first_index: int = 0 if floor_number == 2 else 1
				var previous_tier: String = ""
				var shop_visits: int = 0
				for index: int in range(route.room_count()):
					var room: Dictionary = route.current_room()
					var tier: String = str(room["tier"])
					## v5商店可重复出现但不连续。
					check(not (tier == "shop" and previous_tier == "shop"), "v5 shops never back to back")
					shop_visits += 1 if tier == "shop" else 0
					repeat_shop_seen = repeat_shop_seen or shop_visits >= 2
					previous_tier = tier
					if index == first_index:
						check(tier == "normal", "first combat drawn from normal pool")
						first_seen[str(room["id"])] = true
					elif floor_number == 3 and index == 0:
						check(str(room["id"]) == "chapter3_reward0", "third-floor entry stays fixed")
					elif index == route.room_count() - 2:
						check(tier == "extreme", "single extreme immediately precedes boss")
						extreme_seen[str(room["id"])] = true
					elif index == route.room_count() - 1:
						check(tier == "boss", "boss identity keeps final slot")
					else:
						check(tier in ["normal", "hard", "reward", "shop", "event"], "middle excludes extreme and boss")
					if tier == "event":
						seen[str(room["id"])] = true
						check(index < route.room_count() - 2 and index > first_index, "event only in mixed slots")
					var options: Array[Dictionary] = route.choices()
					if index == route.room_count() - 3:
						check(options.size() == 1 and str(options[0]["tier"]) == "extreme", "extreme tail exposes exactly one gate")
					if index >= first_index and index < route.room_count() - 3:
						for option: Dictionary in options:
							check(str(option["tier"]) in ["normal", "hard", "reward", "shop", "event"], "mixed candidates exclude extreme")
							hard_seen = hard_seen or str(option["id"]) == ("floor2_hard" if floor_number == 2 else "chapter3_hard")
					var copy: EarlyFloorRoute = EarlyFloorRoute.new()
					check(int(route.capture()["version"]) == 7, "default early route captures v7")
					check(copy.restore(JSON.parse_string(JSON.stringify(route.capture()))) and copy.choices() == options, "early v3 round-trip candidates")
					if not options.is_empty():
						check(route.choose(str(options[strategy % options.size()]["id"])), "offered early choice accepted")
				check(route.visited.size() == (6 if floor_number == 2 else 8), "early route lengths unchanged")
			for revision: int in [1, 2]:
				legacy_early_route(floor_number, route_seed, revision)
		check(first_seen.size() == (4 if floor_number == 2 else 3) and not first_seen.has("chapter3_canyon"), "every normal opening identity reached, never the canyon")
		check(extreme_seen.size() == 2, "both floor extremes reached at reserved tail")
		check(hard_seen, "dedicated hard map appears in mixed candidates")
		check(repeat_shop_seen, "v5 routes can revisit the floor shop")
	check(seen.size() == 8, "all eight early mixed event identities reached")

## v1无事件、v2有事件；两版保留原首战及固定hard/extreme/Boss尾段。
func legacy_early_route(floor_number: int, route_seed: int, revision: int) -> void:
	var route: EarlyFloorRoute = EarlyFloorRoute.new()
	route.start(floor_number, route_seed, revision >= 2, revision)
	for index: int in range(route.room_count()):
		var room: Dictionary = route.current_room()
		if index == 0:
			check(str(room["id"]) == ("floor2_street" if floor_number == 2 else "chapter3_reward0"), "legacy fixed entry")
		if floor_number == 3 and index == 1:
			check(str(room["id"]) == "chapter3_sandridge", "legacy fixed third-floor opening")
		if index >= route.room_count() - 3:
			check(str(room["tier"]) == ["hard", "extreme", "boss"][index - route.room_count() + 3], "legacy fixed early-floor tail")
		var copy: EarlyFloorRoute = EarlyFloorRoute.new()
		check(copy.restore(JSON.parse_string(JSON.stringify(route.capture()))) and copy.choices() == route.choices(), "legacy snapshot preserves candidates")
		check(int(copy.capture()["version"]) == revision, "legacy version preserved")
		var options: Array[Dictionary] = route.choices()
		for row: Dictionary in options:
			if revision == 1:
				check(str(row["tier"]) != "event", "v1 routes never insert events")
		if not options.is_empty():
			check(route.choose(str(options[route_seed % options.size()]["id"])), "legacy offered choice accepted")

## 第四层五类事件投放，退役工坊仍可重放v3历史。
func fourth_routes() -> void:
	var seen: Dictionary = {}
	var old_workshop: bool = false
	for route_seed: int in range(256):
		for revision: int in [3, 4, 5, 6, 7, 8]:
			var route: Chapter4Route = Chapter4Route.new()
			route.start(route_seed, false, true, revision)
			for index: int in range(9 if revision >= 5 else 10):
				for room: Dictionary in route.choices():
					if str(room["tier"]) == "event":
						if revision >= 4:
							seen[str(room["id"])] = true
							check(str(room["id"]) != "event_workshop", "workshop never offered in new fourth floor")
						else:
							check(str(room["id"]) in ["event_workshop", "event_dispute", "event_lottery"], "v3 event pool preserved")
							old_workshop = old_workshop or str(room["id"]) == "event_workshop"
				var restored: Chapter4Route = Chapter4Route.new()
				check(restored.restore(route.capture()) and restored.choices() == route.choices(), "fourth v3-v8 candidate compatibility")
				var options: Array[Dictionary] = route.choices()
				if not options.is_empty():
					route.choose(str(options[route_seed % options.size()]["id"]))
	check(seen.size() == 6 and old_workshop, "six event kinds (scout from v8) and historical workshop covered")

## 每个新增房使用本层实际图集，空遭遇不捏造普通波次。
func maps() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EarlyFloorRoute.REGISTRY))
	var rows: Array = data["rooms"].duplicate(true)
	var four: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Chapter4Route.REGISTRY_PATH))
	for row: Dictionary in four["rooms"]:
		if str(row.get("tier", "")) == "event" and bool(row.get("dev_visible", true)):
			var entry: Dictionary = row.duplicate(true)
			entry["chapter"] = 4
			rows.append(entry)
	for row: Dictionary in rows:
		if str(row.get("tier", "")) != "event":
			continue
		var floor_number: int = int(row["chapter"])
		var scene: Node2D = (load(str(row["scene_path"])) as PackedScene).instantiate() as Node2D
		check(int(scene.get("event_floor")) == floor_number, "room exposes actual event floor")
		check(str(scene.get("room_title")) == str(row["title"]) and str(scene.get("encounter").get("theme")).contains(str(row["title"])), "scene and encounter preserve requested event name")
		var ground: TileMapLayer = scene.get_node("GroundTileMapLayer") as TileMapLayer
		var expected: String = "res://resources/floor%d_tileset.tres" % (2 if floor_number == 1 else floor_number)
		check(ground.tile_set.resource_path == expected, "correct floor tileset " + str(row["id"]))
		var source_id: int = ground.get_cell_source_id(Vector2i(5, 5))
		check(source_id == (1 if floor_number == 2 else 0), "first-floor basic source and second-floor urban source")
		check(ground.get_used_cells().size() == 216 and scene.get("encounter").get("waves").is_empty(), "saved geometry and no normal combat waves")
		scene.free()

## 实际早层场景接入事件控制器、本层出口与安全战斗锁。
func live_rooms() -> void:
	var state: Node = root.get_node("GameState")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EarlyFloorRoute.REGISTRY))
	for row: Dictionary in data["rooms"]:
		if str(row["tier"]) != "event":
			continue
		state.call("reset_run")
		state.set("kingslayer_unlocked", true)
		var room: Node2D = (load(str(row["scene_path"])) as PackedScene).instantiate() as Node2D
		room.process_mode = Node.PROCESS_MODE_DISABLED
		root.add_child(room)
		current_scene = room
		for frame: int in range(8):
			await process_frame
		var flow: Node = room.get_node_or_null("EarlyFloorFlow")
		check(flow != null and int(flow.get("chapter")) == int(row["chapter"]), "actual scene installs own floor flow")
		check(room.has_node("Chapter4Event") and not str(room.get("loot_key")).is_empty(), "event setup sees floor loot identity")
		check(room.get("loot_key") == flow.get("loot_key"), "room and flow share transaction key")
		var squad: Node = room.get_node_or_null("MainlineSquad")
		check(squad != null and squad.get("members").size() == (3 if int(row["chapter"]) == 3 else 2), "recruited party size follows actual floor")
		var gate: Node = room.get_node("LevelGate")
		check(not str(gate.get("next_level_path")).contains("/chapter4/"), "standalone early event never escapes to fourth floor")
		room.call("start_event_combat")
		check(not bool(gate.get("gate_active")), "event combat locks exit")
		room.call("_on_room_completed", "event")
		check(bool(gate.get("gate_active")) and state.get("chapter4_loot").is_empty(), "event completion only opens existing exit")
		check(not bool(room.get_node("WaveSpawner").get("enabled")), "normal wave controller remains stopped")
		room.queue_free()
		await process_frame
	state.call("reset_run")
	var flow: Node = (load("res://scene/world/early_floor_flow.gd") as Script).new()
	var path: String = str(flow.call("_floor1_safety_path"))
	state.call("capture_room_checkpoint", 5.0, 0.0)
	state.call("restore_room_checkpoint")
	check(str(flow.call("_floor1_safety_path")) == path, "first-floor optional safety decision never rerolls on retry")
	flow.free()

## 清理测试音频并返回完整结果。
func _run() -> void:
	early_routes()
	fourth_routes()
	maps()
	await live_rooms()
	root.get_node("GameState").call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("EVENT_FLOOR_ROUTES: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)