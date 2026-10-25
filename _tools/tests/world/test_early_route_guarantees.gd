## ===== 穷举实际可选分支：每层额外安全房与二三层跨层商店 =====
extends "res://_tools/tests/support/test_harness.gd"
var leaves: int = 0 ## 实际可走完整路径数。
var state: Node = null ## 真实检查点持有者。

## 等待autoload注册后运行。
func _initialize() -> void:
	_run.call_deferred()

## 不跳过失败，输出可定位上下文。
## 枚举每个展示出口，证明玩家总选战斗也不能避开保障房。
func walk(route: RefCounted, endings: Array[Dictionary]) -> void:
	var options: Array = route.call("choices")
	var current: Dictionary = route.call("current_room")
	var visited: Array = route.get("visited")
	var count: int = int(route.call("room_count"))
	if options.is_empty():
		leaves += 1
		check(visited.size() == count and str(current["tier"]) == "boss", "route completes at boss")
		check(bool(route.call("has_visited_safe_room")), "every actual route has extra safe reward/shop room")
		check(route.get("chapter") == 2 or bool(route.get("prior_floor_shop")) or bool(route.call("has_visited_shop")), "combined floors have actually entered a shop")
		endings.append(route.call("capture"))
		return
	if visited.size() == count - 2:
		check(options.size() == 1 and str(options[0]["tier"]) == "extreme", "guarantees do not consume high-difficulty tail")
	for option: Dictionary in options:
		var copy: RefCounted = load("res://scene/world/early_floor_route.gd").new()
		check(bool(copy.call("restore", JSON.parse_string(JSON.stringify(route.call("capture"))))), "JSON retry preserves in-progress route")
		check(copy.call("choices") == options, "same candidates after retry")
		check(bool(copy.call("choose", str(option["id"]))), "every offered branch is traversable")
		walk(copy, endings)

## 安全房保底不能被章首、事件伏击或仅展示商店候选冒充。
func routes() -> void:
	var shop_on_second: bool = false
	var no_shop_on_second: bool = false
	for route_seed: int in range(128):
		var second: RefCounted = load("res://scene/world/early_floor_route.gd").new()
		second.call("start", 2, route_seed)
		var second_paths: Array[Dictionary] = []
		walk(second, second_paths)
		for path: Dictionary in second_paths:
			var copy: RefCounted = load("res://scene/world/early_floor_route.gd").new()
			check(bool(copy.call("restore", path)), "completed second-floor route restores")
			shop_on_second = shop_on_second or bool(copy.call("has_visited_shop"))
			no_shop_on_second = no_shop_on_second or not bool(copy.call("has_visited_shop"))
		for prior_shop: bool in [false, true]:
			var third: RefCounted = load("res://scene/world/early_floor_route.gd").new()
			third.call("start", 3, route_seed, true, 4, prior_shop)
			check(not bool(third.call("has_visited_safe_room")), "chapter-three initial room does not satisfy new safety guarantee")
			var endings: Array[Dictionary] = []
			walk(third, endings)
			var saved: Dictionary = third.call("capture")
			saved["prior_floor_shop"] = "true"
			var before: Dictionary = third.call("capture")
			check(not bool(third.call("restore", saved)) and third.call("capture") == before, "malformed cross-floor flag rejected atomically")
	check(shop_on_second and no_shop_on_second, "second floor can vary shop placement across both floors")

## v1/v2/v3已开始的路线不因新保障规则重排。
func historical() -> void:
	for revision: int in [1, 2, 3]:
		for chapter: int in [2, 3]:
			for route_seed: int in range(16):
				var route: RefCounted = load("res://scene/world/early_floor_route.gd").new()
				route.call("start", chapter, route_seed, revision >= 2, revision)
				while true:
					var saved: Dictionary = route.call("capture")
					var copy: RefCounted = load("res://scene/world/early_floor_route.gd").new()
					check(bool(copy.call("restore", JSON.parse_string(JSON.stringify(saved)))) and copy.call("capture") == saved and copy.call("choices") == route.call("choices"), "historical snapshot and next choices unchanged")
					var options: Array = route.call("choices")
					if options.is_empty():
						break
					check(bool(route.call("choose", str(options[route_seed % options.size()]["id"]))), "historical branch advances")

## 加载真实三层章首，由EarlyFloorFlow从二层完成快照携带已选商店标记。
func live_handoff(prior_shop: bool) -> void:
	state.call("reset_run")
	var second: RefCounted = load("res://scene/world/early_floor_route.gd").new()
	second.call("start", 2, 9)
	var all_paths: Array[Dictionary] = []
	walk(second, all_paths)
	var selected: Dictionary = {}
	for saved: Dictionary in all_paths:
		var candidate: RefCounted = load("res://scene/world/early_floor_route.gd").new()
		candidate.call("restore", saved)
		if bool(candidate.call("has_visited_shop")) == prior_shop:
			selected = saved
			break
	check(not selected.is_empty(), "handoff fixture has requested real shop history")
	state.set("early_floor_route_state", selected)
	check(change_scene_to_file("res://scene/chapter3/chapter3_reward0.tscn") == OK, "live third-floor initial loads")
	await scene_changed
	var deadline: int = Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		for dialogue: Node in current_scene.find_children("*", "SquadDialogue", true, false):
			if bool(dialogue.get("_playing")):
				dialogue.call("_process", 30.0)
		if str(current_scene.get("practice_stage")) == "mount":
			break
		await create_timer(0.02, true, false, true).timeout
	var flow: Node = current_scene.get_node("EarlyFloorFlow")
	var route: RefCounted = flow.get("route")
	check(route != null and bool(route.get("prior_floor_shop")) == prior_shop, "live chapter handoff preserves actual second-floor shop history")
	var snapshot: Dictionary = route.call("capture")
	check(int(snapshot["version"]) == 6, "live handoff starts guaranteed v6 route")
	var squad: Node = current_scene.get_node("MainlineSquad")
	squad.call("save_party")
	state.call("capture_squad_checkpoint", squad.get("members"), str(squad.get("members")[int(squad.get("controlled_index"))].get("role_id")))
	state.set("early_floor_route_state", {})
	state.call("restore_room_checkpoint")
	check(state.get("early_floor_route_state") == snapshot, "actual checkpoint restores route and cross-floor shop flag together")
	current_scene.queue_free()
	current_scene = null
	await process_frame
	await create_timer(0.3, true, false, true).timeout

## 纯路线穷举加真实跨层和检查点验证。
func _run() -> void:
	state = root.get_node("GameState")
	routes()
	historical()
	await live_handoff(false)
	await live_handoff(true)
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.3, true, false, true).timeout
	print("ROUTE_GUARANTEES checks=%d leaves=%d failures=%d" % [checks, leaves, failures])
	quit(1 if failures > 0 else 0)
