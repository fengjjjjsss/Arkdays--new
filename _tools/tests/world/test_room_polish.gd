## ===== 房间衔接与事件打磨：渐黑换房/BGM、第四五层黑屏预载与分段进度、开始界面碎骨、局外记录、减波、内讧扭打、交换商与少女 =====
## 运行：godot --headless --path . --script res://_tools/tests/world/test_room_polish.gd
extends "res://_tools/tests/support/test_harness.gd"


## 现行波数，删波规则见 gameplay.md；改波次时同步此表。
const WAVES: Dictionary = {
	"level_0": 4, "level_1": 3, "level_2": 3, "level_3": 4, "level_4": 5,
	"floor2_level_1": 4, "floor2_level_2": 4, "floor2_level_3": 5, "floor2_level_4": 4, "floor2_level_5": 4,
	"floor2_level_6": 5, "floor2_level_7": 5, "floor2_hard_level": 4, "floor2_extreme_level": 5,
	"chapter3_level_1": 4, "chapter3_level_2": 4, "chapter3_level_3": 5, "chapter3_level_4": 4, "chapter3_level_5": 5,
	"chapter3_level_6": 5, "chapter3_level_7": 5, "chapter3_hard_level": 5, "chapter3_extreme_level": 5,
	"chapter4_normal_1": 3, "chapter4_normal_2": 4, "chapter4_normal_3": 3, "chapter4_normal_4": 4, "chapter4_normal_5": 3,
	"chapter4_normal_6": 4, "chapter4_hard_1": 4, "chapter4_hard_2": 5, "chapter4_hard_3": 4, "chapter4_hard_4": 5,
	"chapter4_hard_5": 5, "chapter4_extreme_1": 4, "chapter4_extreme_2": 5,
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_waves()
	var fade: Node = root.get_node("RoomFade")
	check(bool(fade.get("instant")), "regression scripts default to instant scene changes")
	fade.set("force_fade", true)
	var audio: Node = root.get_node("AudioManager")
	var bgm: AudioStreamPlayer = audio.get_node("BGM") as AudioStreamPlayer
	check(int(fade.call("go", "res://scene/missing_room.tscn")) == ERR_FILE_NOT_FOUND, "missing room returns error without fading")
	check(float(fade.call("cover_alpha")) == 0.0, "cover stays clear on error")

	## 开始界面：碎骨正面空手，局外记录行；用空存档目录，真实存档达成结局时画面会换成黄昏。
	root.get_node("SaveManager").set("save_dir", "user://test_room_polish")
	check(change_scene_to_file("res://scene/title_screen.tscn") == OK, "open title")
	await scene_changed
	for frame: int in range(6):
		await process_frame
	var skull_root: Node = current_scene.find_child("Actor_skull", true, false)
	var visual: Node = null
	for child: Node in skull_root.get_children():
		if child.get_script() != null and str(child.get_script().resource_path).ends_with("title_skull_visual.gd"):
			visual = child
	check(visual != null and str(visual.get("locomotion_facing")) == "down", "title Skull faces front")
	check(visual != null and bool(visual.get("weapon_visible")), "title Skull carries the gameplay launcher")
	## 出击/通关与永久解锁按存档记录，显示在各槽位行里（test_save_system 覆盖），标题不再有全局记录行。
	check(current_scene.find_child("RunRecord", true, false) == null, "title has no global run record line")

	## 渐黑换房：先变黑、黑屏期间无音乐，新房间一进入就播自己的BGM，再渐亮。
	check(int(fade.call("go", "res://scene/floor2/floor2_street.tscn")) == OK, "fade go accepted")
	check(int(fade.call("go", "res://scene/floor1/floor1_0.tscn")) == OK and bool(fade.get("busy")), "second request ignored while busy")
	var saw_black_silence: bool = false
	var deadline: int = Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < deadline and (current_scene == null or current_scene.scene_file_path != "res://scene/floor2/floor2_street.tscn"):
		if float(fade.call("cover_alpha")) >= 0.99 and not bgm.playing:
			saw_black_silence = true
		await process_frame
	check(saw_black_silence, "screen fully black with BGM stopped before the room changes")
	check(current_scene != null and current_scene.scene_file_path == "res://scene/floor2/floor2_street.tscn", "fade lands in requested room")
	await process_frame
	var expected: AudioStream = audio.call("bgm_for_scene", "res://scene/floor2/floor2_street.tscn", "", "main") as AudioStream
	check(bgm.playing and bgm.stream == expected, "new room BGM starts on entry")
	check(not paused, "tree unpaused after fade")
	deadline = Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and bool(fade.get("busy")):
		await process_frame
	check(float(fade.call("cover_alpha")) <= 0.01 and not bool(fade.get("busy")), "cover fades back in")

	## 第四、五层换房：全黑期间按层预载演员资源，右下角显示预载斜片；同层再换房不再等待。
	var warmup: Script = load("res://scene/world/room_warmup.gd") as Script
	var floor5: Array = warmup.call("floor_actor_ids", "res://scene/chapter5/chapter5_boss.tscn") as Array
	check(floor5.has("enemy_chen") and floor5.has("c5_police_mortar") and floor5.has("support_sarkaz_centurion") and floor5.has("support_placeholder"), "floor 5 warmup covers boss groups, floor 5 units, the centurion and supports")
	check((warmup.call("floor_actor_ids", "res://scene/floor2/floor2_street.tscn") as Array).is_empty(), "earlier floors warm nothing")
	var progress: Control = fade.get_node("WarmupProgress") as Control
	check(not progress.visible, "loading hint hidden outside warmup")
	check(int(fade.call("go", "res://scene/chapter4/chapter4_normal_1.tscn")) == OK, "fade into a floor 4 room")
	var saw_loading: bool = false
	deadline = Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and bool(fade.get("busy")):
		if progress.visible and float(fade.call("cover_alpha")) >= 0.99:
			saw_loading = true
		await process_frame
	check(saw_loading and not progress is Label and is_equal_approx(float(fade.get("_progress")), 1.0), "floor 4 entry shows progress on the black screen")
	check(current_scene != null and current_scene.scene_file_path == "res://scene/chapter4/chapter4_normal_1.tscn" and not progress.visible, "floor 4 room entered and the hint hidden")
	check(bool(warmup.call("is_warm", "police_melee")) and int(warmup.call("prepare", "res://scene/chapter4/chapter4_normal_2.tscn")) == 0, "floor 4 actors stay resident for the next room")
	fade.set("force_fade", false)

	## 内讧：6 名敌人分三对扭打，位置在演出中变化；开战后演出停止并启用敌人。
	await _goto("res://scene/events/floor2_event_infighting.tscn")
	var combat: Node = _find_method(current_scene, "brawl_pairs")
	check(combat != null, "infighting combat node present")
	if combat != null:
		var enemies: Array = combat.get("enemies")
		check(enemies.size() == 6, "six infighting enemies: %d" % enemies.size())
		check(int(combat.call("brawl_pairs")) == 3, "three brawling pairs")
		var start: Array[Vector2] = []
		for enemy: Node2D in enemies:
			start.append(enemy.position)
		var moved: bool = false
		var brawl_end: int = Time.get_ticks_msec() + 2500
		while Time.get_ticks_msec() < brawl_end and not moved:
			await process_frame
			for index: int in range(enemies.size()):
				if (enemies[index] as Node2D).position.distance_to(start[index]) > 2.0:
					moved = true
		check(moved, "brawlers lunge and recoil")
		var left: Node2D = enemies[0] as Node2D
		var right: Node2D = enemies[1] as Node2D
		var left_sprite: AnimatedSprite2D = left.get_node("AnimatedSprite2D") as AnimatedSprite2D
		var right_sprite: AnimatedSprite2D = right.get_node("AnimatedSprite2D") as AnimatedSprite2D
		check(not left_sprite.flip_h and right_sprite.flip_h and left.position.x < right.position.x, "pairs face each other")
		check(left.process_mode == Node.PROCESS_MODE_DISABLED and not left.is_in_group(&"enemy"), "brawl is staged, enemies not yet hostile")
		check(bool(combat.call("start", "infighting")), "infighting starts")
		check(int(combat.call("brawl_pairs")) == 0 and left.is_in_group(&"enemy"), "brawl stops when the fight starts")
		combat.call("finish", true)

	## 交换商：三个提议标签一致，靠近只见提示，按 E 后才显示交换内容。
	root.get_node("GameState").set("collectibles", {"C001": 1, "C002": 1, "C006": 1})
	await _goto("res://scene/events/chapter3_event_exchange.tscn")
	var controller: Node = _find_method(current_scene, "_expansion_description")
	if controller != null:
		var labels: Array[String] = []
		for entry: Dictionary in controller.get("props") as Array:
			if str(entry.get("action", "")).begins_with("exchange:"):
				labels.append(str(entry.get("text", "")))
		check(not labels.is_empty(), "exchange offers built")
		check(labels.is_empty() or (labels[0].begins_with("交换") and not labels[0].contains("→")), "exchange labels hide contents: " + str(labels))
		if not labels.is_empty():
			check(not str(controller.call("_expansion_description", "exchange:0")).contains("→"), "near offer shows no detail")
			controller.set("pending_action", "exchange:0")
			check(str(controller.call("_expansion_description", "exchange:0")).contains("换得"), "detail after interaction")
	else:
		check(false, "exchange controller present")

	print("ROOM_POLISH checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _check_waves() -> void:
	for name: String in WAVES:
		var resource: Resource = load("res://resources/config/%s.tres" % name)
		var count: int = (resource.get("waves") as Array).size()
		check(count == int(WAVES[name]), "%s waves %d == %d" % [name, count, int(WAVES[name])])
	var normal: Array = load("res://resources/config/chapter4_normal_1.tres").get("waves")
	check(str((normal[1] as Dictionary).get("name", "")).begins_with("02 · "), "chapter4 wave names renumbered")


func _goto(path: String) -> void:
	check(change_scene_to_file(path) == OK, "load " + path)
	await scene_changed
	for frame: int in range(240):
		await process_frame
		var ui: Node = current_scene.get_node_or_null("UI")
		if frame > 20 and (ui == null or not bool(ui.get("level_intro_playing"))):
			break


func _find_method(node: Node, method: String) -> Node:
	if node.has_method(method):
		return node
	for child: Node in node.get_children():
		var found: Node = _find_method(child, method)
		if found != null:
			return found
	return null
