## ===== 路线呈现回归：真实二三四章出口与标题，注册名保持不变 =====
extends "res://_tools/tests/support/test_harness.gd"
const PRESENTATION: Script = preload("res://scene/world/room_presentation.gd")
var actual_titles: int = 0 ## 检查过的真实标题节点。
var actual_gates: int = 0 ## 检查过的真实出口标签。
var state: Node = null ## 实际autoload。

## 延迟到autoload就绪。
func _initialize() -> void:
	_run.call_deferred()

## 记录失败并继续检查其他地图。
## 等待延迟安装完成，保留标题在屏幕上以便读取实际Label。
func _settle() -> void:
	for frame: int in range(12):
		await process_frame
		await physics_frame

## 检查实际白字标签只有地图名，没有关卡编号。
func _check_title(room: Node) -> void:
	var layer: Node = room.get_node_or_null("UI/LevelIntro")
	check(layer != null, "actual intro layer: " + room.scene_file_path)
	if layer == null:
		return
	for child: Node in layer.get_children():
		if child is Label:
			actual_titles += 1
			var text: String = (child as Label).text
			check(not text.is_empty(), "intro retains actual map name")
			check(PRESENTATION.title_without_number(text) == text, "actual title has no number: " + text)

## 第一层保留完整关卡名，直接读取五张真实白字Label。
func _test_first_titles() -> void:
	for index: int in range(5):
		check(change_scene_to_file("res://scene/floor1/floor1_%d.tscn" % index) == OK, "load first-floor title")
		await _settle()
		_check_title(current_scene)
		paused = false
## 二三章完整路线的出口显示类别，同时保留原描述中的真实名称。
func _test_early(chapter: int) -> void:
	var route: RefCounted = load("res://scene/world/early_floor_route.gd").new()
	route.call("start", chapter, 731)
	for depth: int in range(6 if chapter == 2 else 8):
		var descriptor: Dictionary = route.call("current_room")
		var options: Array = route.call("choices")
		var names_before: Array = options.duplicate(true)
		state.set("early_floor_route_state", route.call("capture"))
		check(change_scene_to_file(str(descriptor["scene_path"])) == OK, "load early route room")
		await _settle()
		_check_title(current_scene)
		var flow: Node = current_scene.get_node("EarlyFloorFlow")
		var gates: Array = flow.get("gates")
		for index: int in range(options.size()):
			var label: Label = gates[index].get_node("RouteTitle") as Label
			actual_gates += 1
			check(label.text == PRESENTATION.area_label(str(options[index]["tier"])), "early real gate label")
			check(not label.text.contains(str(options[index]["title"])), "early gate hides destination name")
		check(flow.get("options") == names_before, "runtime route descriptors keep original titles")
		check(route.call("choices") == names_before, "original route options unchanged")
		if not options.is_empty():
			route.call("choose", str(options[0]["id"]))

## 第四章真实场景依照正式路线遍历；隐藏分支与Boss也检查实际标签。
func _test_fourth() -> void:
	var route: RefCounted = load("res://scene/chapter4/chapter4_route.gd").new()
	route.call("start", 731)
	for depth: int in range(9):
		var descriptor: Dictionary = route.call("current_room")
		if str(descriptor["tier"]) in ["normal", "hard"]:
			route.call("record_completion", str(descriptor["id"]), "occupation")
		var options: Array = route.call("choices")
		var before: Array = options.duplicate(true)
		state.set("chapter4_route_state", route.call("capture"))
		state.set("campaign_dialogue_seen", {"chapter4_intro": true})
		check(change_scene_to_file(str(descriptor["scene_path"])) == OK, "load fourth-floor room")
		await _settle()
		_check_title(current_scene)
		var gates: Array = current_scene.get("exits")
		for index: int in range(options.size()):
			var label: Label = gates[index].get("_title_label") as Label
			actual_gates += 1
			check(label.text == PRESENTATION.area_label(str(options[index]["tier"])), "fourth real gate label: " + label.text)
			check(label.text != str(options[index]["title"]), "fourth gate hides destination name")
		check(route.call("choices") == before, "fourth registry names unchanged")
		if not options.is_empty():
			route.call("choose", str(options.back()["id"]))

## 直达重新分类的旧地图时也按真实注册难度结算搜刮与源石锭。
func _test_direct_old_tiers() -> void:
	for spec: Array in [["floor2/floor2_junction", "hard", 10], ["floor2/floor2_foundry", "extreme", 18], ["chapter3/chapter3_watchtower", "hard", 11], ["chapter3/chapter3_camp", "hard", 11], ["chapter3/chapter3_pass", "extreme", 19], ["floor2/floor2_arena", "normal", 6], ["chapter3/chapter3_heart", "normal", 7]]:
		state.call("reset_run")
		state.set("kingslayer_unlocked", true)
		state.set("skullshatterer_unlocked", true)
		check(change_scene_to_file("res://scene/%s.tscn" % str(spec[0])) == OK, "direct old map loads")
		await _settle()
		var flow: Node = current_scene.get_node("EarlyFloorFlow")
		check(flow.get("route") == null, "direct old map does not forge a formal route")
		flow.call("complete_combat")
		var loot: Dictionary = state.get("chapter4_loot")[str(flow.get("loot_key"))]
		check(str(loot["tier"]) == str(spec[1]), "direct old map keeps registered loot tier")
		check(int(loot["base_ingots"]) == int(spec[2]), "direct old map uses registered currency tier")
## 比较候选身份而非显示分类，验证旧快照与原随机路线保持兼容。
func _ids(options: Array) -> Array[String]:
	var result: Array[String] = []
	for option: Dictionary in options:
		result.append(str(option["id"]))
	return result

## 旧图原normal分类作为测试基线；v1/v2各100种子重放原候选与存档。
func _test_seed_compatibility() -> void:
	for chapter: int in [2, 3]:
		for revision: int in [1, 2]:
			for seed_number: int in range(100):
				var route: RefCounted = load("res://scene/world/early_floor_route.gd").new()
				var legacy: RefCounted = load("res://scene/world/early_floor_route.gd").new()
				route.call("start", chapter, seed_number, revision >= 2, revision)
				legacy.call("start", chapter, seed_number, revision >= 2, revision)
				for row: Dictionary in legacy.get("rooms"):
					var id: String = str(row["id"])
					if not id.ends_with("_hard") and not id.ends_with("_extreme") and str(row["tier"]) in ["hard", "extreme"]:
						row["tier"] = "normal"
				while not (route.call("choices") as Array).is_empty():
					var options: Array = route.call("choices")
					check(_ids(options) == _ids(legacy.call("choices")), "old map classification keeps candidate IDs")
					var next: int = (route.get("visited") as Array).size()
					if next < int(route.call("room_count")) - 3:
						for option: Dictionary in options:
							check(not str(option["id"]).ends_with("_hard") and not str(option["id"]).ends_with("_extreme"), "dedicated challenges stay out of mixed pool")
					elif next < int(route.call("room_count")) - 1:
						for option: Dictionary in options:
							check(str(option["id"]).ends_with("_hard") or str(option["id"]).ends_with("_extreme"), "fixed challenge tail preserved")
					var chosen: String = str(options[seed_number % options.size()]["id"])
					check(bool(route.call("choose", chosen)) and bool(legacy.call("choose", chosen)), "same actual branch replays")
					var restored: RefCounted = load("res://scene/world/early_floor_route.gd").new()
					check(bool(restored.call("restore", legacy.call("capture"))), "old snapshot restores after classification")
					check(_ids(restored.call("choices")) == _ids(route.call("choices")), "restored snapshot keeps candidates")
## 固定字符串边界、完整实际路线与注册文件逐字节不变。
func _run() -> void:
	state = root.get_node("GameState")
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	var registries: Dictionary = {}
	for path: String in ["res://resources/config/early_floor_rooms.json", "res://resources/config/chapter4_rooms.json"]:
		registries[path] = FileAccess.get_file_as_string(path)
	for sample: Array in [["0-0 小试牛刀", "小试牛刀"], ["1-1 废城封锁线", "废城封锁线"], ["2-8 魔剑所指", "魔剑所指"], ["4-NO.01 龙门街道", "龙门街道"], ["4-no.18 · 龙门指挥厅", "龙门指挥厅"], ["前线补给 · 峡谷补给站", "前线补给 · 峡谷补给站"], ["沙脊哨道", "沙脊哨道"]]:
		check(PRESENTATION.title_without_number(str(sample[0])) == str(sample[1]), "number stripping: " + str(sample[0]))
	var labels: Dictionary = {"normal": "战斗的区域", "hard": "危险的区域", "extreme": "凶险的区域", "boss": "险路恶敌", "reward": "安全的角落", "shop": "安全的角落", "event": "未知的区域", "hidden": "未知的区域", "other": "未知的区域", "": "未知的区域"}
	for tier: String in labels:
		check(PRESENTATION.area_label(tier) == str(labels[tier]), "tier presentation " + tier)
	_test_seed_compatibility()
	await _test_first_titles()
	await _test_early(2)
	await _test_early(3)
	await _test_fourth()
	await _test_direct_old_tiers()
	for path: String in registries:
		check(FileAccess.get_file_as_string(path) == str(registries[path]), "registry bytes unchanged")
	check(actual_titles == 28, "all 28 actual room titles checked")
	check(actual_gates >= 30, "actual exits across all three chapters checked")
	print("ROUTE_PRESENTATION_RESULT checks=%d failures=%d titles=%d gates=%d" % [checks, failures, actual_titles, actual_gates])
	paused = false
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await process_frame
	quit(0 if failures == 0 else 1)
