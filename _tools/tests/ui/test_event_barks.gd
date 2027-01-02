## ===== 事件房新实物与头顶吵架字幕：碰撞、接口、演出等待、节奏与不抢输入 =====
extends "res://_tools/tests/support/test_harness.gd"
var prop_script: Script = null ## 被测实物脚本；autoload 就绪后再加载。
var barks_script: Script = null ## 被测字幕脚本。
var event_script: Script = null ## 真实控制器脚本，只当数据容器。
const STEP: float = 0.1 ## 手动推进步长。

## 等待autoload后运行。
func _initialize() -> void:
	_run.call_deferred()

## 显式记录失败。
## 运行时生成只带一个布尔属性的假节点，模拟队伍 cinematic 与标题。
func flag_node(node_name: String, property: String) -> Node:
	var script: GDScript = GDScript.new()
	script.source_code = "extends Node\nvar %s: bool = true\n" % property
	script.reload()
	var node: Node = Node.new()
	node.set_script(script)
	node.name = node_name
	return node

## 建一个实物并加入父节点。
func make_prop(parent: Node, style: String, at: Vector2, text: String) -> Node2D:
	var prop: Node2D = prop_script.new() as Node2D
	prop.position = at
	prop.set("kind", style)
	prop.set("caption", text)
	parent.add_child(prop)
	return prop

## 手动推进字幕节点若干秒。
func advance(barks: Node, seconds: float) -> void:
	for index: int in range(int(round(seconds / STEP))):
		barks.call("_process", STEP)

## 按控制器真实字段组装一间假事件房，并挂上字幕节点。
func make_room(kind: String, key: String) -> Dictionary:
	var room: Node2D = Node2D.new()
	room.name = "FakeRoom_" + kind
	var ui: Node = flag_node("UI", "level_intro_playing")
	var squad: Node = flag_node("MainlineSquad", "cinematic")
	room.add_child(ui)
	room.add_child(squad)
	var controller: Node2D = event_script.new() as Node2D
	room.add_child(controller)
	root.add_child(room)
	controller.set_process(false)
	controller.set_process_input(false)
	controller.set("room", room)
	controller.set("kind", kind)
	controller.set("key", key)
	return {"room": room, "ui": ui, "squad": squad, "controller": controller}

## 新旧实物、吵架与点缀三组检查。
func _run() -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	prop_script = load("res://scene/chapter4/chapter4_event_prop.gd") as Script
	barks_script = load("res://scene/events/event_barks.gd") as Script
	event_script = load("res://scene/chapter4/chapter4_event.gd") as Script
	await check_props()
	await check_field_art()
	await check_dispute(state)
	await check_ambient()
	print("EVENT_BARKS checks=%d failures=%d" % [checks, failures])
	await create_timer(0.1).timeout
	quit(1 if failures > 0 else 0)

## 两页图集分区不得串色；机器按各自状态响应，陈列和角色不共用脚部阻挡。
func check_field_art() -> void:
	var art: Script = load("res://scene/events/field_stall_art.gd") as Script
	for key: String in ["REGIONS", "DISPLAY_REGIONS"]:
		var regions: Dictionary = art.get_script_constant_map()[key]
		var page: Texture2D = art.get_script_constant_map()["SHEET" if key == "REGIONS" else "DISPLAYS"]
		var bounds: Rect2 = Rect2(Vector2.ZERO, page.get_size())
		var seen: Array[Rect2] = []
		for id: String in regions:
			var region: Rect2 = regions[id]
			check(bounds.encloses(region) and region.has_area(), id + " atlas bounds")
			for other: Rect2 in seen:
				check(not region.intersects(other), id + " atlas gutter")
			seen.append(region)
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var floor_art: Node2D = Node2D.new()
	floor_art.name = "GroundTileMapLayer"
	room.add_child(floor_art)
	for repeat: int in range(2):
		art.call("stage", room, "workshop")
	check(floor_art.get_child_count() == 1 and floor_art.has_node("EventDressing/Tarp"), "workshop rebuild keeps one floor layer")
	check(floor_art.find_children("*", "CollisionObject2D", true, false).is_empty(), "floor art adds no collision")
	var variants: Dictionary = {"drink":"VendingMachine", "machine":"ReconstructionTerminal", "lottery":"LotteryTerminal", "bench":"Workbench", "map":"RouteMap", "wish":"AbandonedSupplies"}
	var used: Array[Rect2] = []
	for style: String in variants:
		var prop: Node2D = make_prop(room, style, Vector2.ZERO, style)
		var part: Node2D = prop.get_node(variants[style]) as Node2D
		var texture: AtlasTexture = part.get("source_texture") as AtlasTexture
		check(texture != null and not used.has(texture.region), style + " distinct sprite")
		used.append(texture.region)
		check(prop.call("_foot_size") == (Vector2(16,10) if style == "wish" else Vector2(18,10)), style + " unchanged feet")
		if style in ["machine", "drink", "wish"]:
			prop.set("spent", true)
			prop.call("_process", 0.1)
			check(not (prop.get("_light") as Sprite2D).visible and part.modulate.r < 0.7, style + " spent light off")
	room.queue_free()
	await process_frame

## 所有实物都能建出脚部碰撞、保留接口并完成绘制帧。
func check_props() -> void:
	var holder: Node2D = Node2D.new()
	root.add_child(holder)
	var sizes: Dictionary = {"npc": Vector2(10,8), "bench": Vector2(18,10), "machine": Vector2(18,10), "lottery": Vector2(18,10), "crate": Vector2(18,10), "merchant": Vector2(30,10), "wish": Vector2(16,10), "cage": Vector2(24,10), "girl": Vector2(10,8)}
	var made: Array[Node2D] = []
	for style: String in sizes.keys():
		var prop: Node2D = make_prop(holder, style, Vector2(40 + made.size() * 30, 80), "标签" + style)
		made.append(prop)
		check(prop is StaticBody2D and (prop as StaticBody2D).collision_layer == 1, style + " static body layer")
		var shape: CollisionShape2D = null
		var label: Label = null
		for child: Node in prop.get_children():
			if child is CollisionShape2D:
				shape = child as CollisionShape2D
			elif child is Label:
				label = child as Label
		check(shape != null and (shape.shape as RectangleShape2D).size == sizes[style], style + " foot collision size")
		check(label != null and label.text == "标签" + style, style + " caption label")
		check(prop.get("active") == false and prop.get("spinning") == false, style + " interface defaults")
		prop.set("active", true)
		prop.set("spinning", style == "lottery")
	check(made[0].get("has_npc_art") == true, "npc keeps soldier art")
	check(made[8].get("has_npc_art") == true and made[8].get_node_or_null("WoundedCaster") != null, "girl reuses wounded Rhodes caster art")
	for index: int in range(4):
		await process_frame
	check(float(made[6].get("glow_tick")) > 0.0, "wish idles")
	check(float(made[3].get("reel_tick")) > 0.0, "lottery still spins")
	holder.queue_free()
	await process_frame

## 吵架：演出期间沉默；放行后谨慎方先说、急躁方隔开回嘴；低频；了结后停。
func check_dispute(state: Node) -> void:
	var parts: Dictionary = make_room("dispute", "test_event_barks_dispute")
	var controller: Node2D = parts["controller"]
	var cautious: Node2D = make_prop(controller, "npc", Vector2(76,67), "谨慎的小兵")
	var rash: Node2D = make_prop(controller, "npc", Vector2(212,67), "急躁的小兵")
	var crate: Node2D = make_prop(controller, "crate", Vector2(113,72), "物资箱")
	var props: Array[Dictionary] = [{"node": cautious, "action": "blood", "text": ""}, {"node": rash, "action": "danger", "text": ""}, {"node": crate, "action": "", "text": ""}]
	controller.set("props", props)
	var barks: Node = barks_script.new() as Node
	controller.add_child(barks)
	barks.call("setup", controller)
	barks.set_process(false)
	check(not barks.is_processing_input() and not barks.is_processing_unhandled_input() and not barks.is_processing_unhandled_key_input(), "barks never reads input")
	advance(barks, 12.0)
	check((barks.get("spoken_log") as Array).is_empty(), "silent during title + cinematic")
	(parts["ui"] as Node).set("level_intro_playing", false)
	advance(barks, 6.0)
	check((barks.get("spoken_log") as Array).is_empty(), "silent while squad cinematic")
	(parts["squad"] as Node).set("cinematic", false)
	advance(barks, 0.6)
	check((barks.get("spoken_log") as Array).is_empty(), "short settle delay after cinematic")
	advance(barks, 1.0)
	var lines_log: Array = barks.get("spoken_log")
	check(lines_log.size() == 1 and str(lines_log[0]["text"]) == "交出补给，少惹麻烦！" and int(lines_log[0]["node_id"]) == cautious.get_instance_id(), "cautious soldier opens")
	check("交出补给，少惹麻烦！" in (barks.call("visible_lines") as Array), "line visible overhead")
	var label: Label = null
	for node: Node in barks.find_children("*", "Label", true, false):
		label = node as Label
	check(label != null and label.theme != null and label.theme.resource_path == "res://resources/ui/floor2_shared_theme.tres", "same subtitle theme as combat barks")
	check(label != null and label.position.y < cautious.get_global_transform_with_canvas().origin.y - 20.0, "subtitle above head")
	advance(barks, 2.0)
	check((barks.get("spoken_log") as Array).size() == 1, "reply waits for first line")
	advance(barks, 2.5)
	lines_log = barks.get("spoken_log")
	check(lines_log.size() == 2 and str(lines_log[1]["text"]) == "冲过去！哪有给他们的道理！" and int(lines_log[1]["node_id"]) == rash.get_instance_id(), "rash soldier replies")
	check(not ("交出补给，少惹麻烦！" in (barks.call("visible_lines") as Array)), "lines do not overlap")
	advance(barks, 60.0)
	lines_log = barks.get("spoken_log")
	var min_gap: float = 999.0
	for index: int in range(1, lines_log.size()):
		min_gap = minf(min_gap, float(lines_log[index]["time"]) - float(lines_log[index - 1]["time"]))
	check(lines_log.size() >= 6 and lines_log.size() <= 12, "low frequency over a minute: %d" % lines_log.size())
	check(min_gap >= 3.9, "gap between lines %.2f" % min_gap)
	check(not paused and controller.get("pending_action") == "", "no pause, no interaction state touched")
	check(barks.find_children("*", "AudioStreamPlayer", true, false).is_empty() and barks.find_children("*", "PanelContainer", true, false).is_empty(), "no voice audio or dialogue panel")
	(parts["squad"] as Node).set("cinematic", true)
	barks.call("_process", STEP)
	check((barks.call("visible_lines") as Array).is_empty(), "story cinematic hides subtitles")
	(parts["squad"] as Node).set("cinematic", false)
	(state.get("chapter4_events") as Dictionary)["test_event_barks_dispute"] = {"resolved": true}
	var before: int = (barks.get("spoken_log") as Array).size()
	advance(barks, 30.0)
	check((barks.get("spoken_log") as Array).size() == before, "resolved dispute goes quiet")
	(state.get("chapter4_events") as Dictionary).erase("test_event_barks_dispute")
	(parts["room"] as Node).queue_free()
	await process_frame
	await process_frame

## 点缀：交换商只冒中性短句且有上限，三个交换选项无台词。
func check_ambient() -> void:
	var parts: Dictionary = make_room("merchant", "test_event_barks_merchant")
	(parts["ui"] as Node).set("level_intro_playing", false)
	(parts["squad"] as Node).set("cinematic", false)
	var controller: Node2D = parts["controller"]
	var merchant: Node2D = make_prop(controller, "merchant", Vector2(144,64), "藏品交换商")
	var cloak: ShaderMaterial = merchant.get_node("Trader").material as ShaderMaterial
	check(cloak.get_shader_parameter("concealed_cloak") and float(cloak.get_shader_parameter("pixel_size")) == 0.5,
		"exchange merchant keeps a covered face on the finer foreground grid")
	var props: Array[Dictionary] = [{"node": merchant, "action": "talk", "text": ""}]
	for slot: int in range(3):
		props.append({"node": make_prop(controller, "crate", Vector2(88 + slot * 56, 119), "选项"), "action": "swap:%d" % slot, "text": ""})
	controller.set("props", props)
	var barks: Node = barks_script.new() as Node
	controller.add_child(barks)
	barks.call("setup", controller)
	barks.set_process(false)
	advance(barks, 120.0)
	var lines_log: Array = barks.get("spoken_log")
	check(lines_log.size() >= 1 and lines_log.size() <= 3, "ambient capped: %d" % lines_log.size())
	for row: Dictionary in lines_log:
		check(int(row["node_id"]) == merchant.get_instance_id(), "only merchant speaks")
		check(not ("稀有" in str(row["text"])) and not ("价格" in str(row["text"])), "no rarity talk")
	(parts["room"] as Node).queue_free()
	await process_frame
	await process_frame
