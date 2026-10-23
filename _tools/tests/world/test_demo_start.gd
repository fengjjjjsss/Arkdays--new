## ===== 浓缩试玩开局：第二层初始房的开局搜刮与双人引导 =====
## 真实房间、真实输入；不写玩家档案。
extends "res://_tools/tests/support/test_harness.gd"

const DEMO_BUILD: String = "res://scene/systems/demo_build.gd" ## 运行期加载，避免编译期依赖 autoload。
const FIRST_ROOM: String = "res://scene/floor2/floor2_start.tscn" ## 试玩入口房间。

## 等autoload进入树后运行。
func _initialize() -> void:
	_run.call_deferred()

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

## 按住动作若干物理帧后松开。
func hold(action: StringName, frames: int) -> void:
	Input.action_press(action)
	for frame: int in range(frames):
		await physics_frame
	Input.action_release(action)
	await physics_frame

## 推进真实对白，不覆盖剧情状态标记。
func dialogues(node: Node) -> void:
	if node is SquadDialogue and bool(node.get("_playing")):
		node.call("_process", 100.0)
	for child: Node in node.get_children():
		dialogues(child)

## 等真实标题、章首对白结束，开局搜刮弹出。
func settle_until_loot() -> Node:
	var deadline: int = Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		dialogues(current_scene)
		var loot: Node = current_scene.get_node_or_null("DemoOpeningLoot")
		if loot != null and str(loot.get("phase")) == "list":
			return loot
		await create_timer(0.02, true, false, true).timeout
	return null

## 当前主控角色。
func controlled(squad: Node) -> Node2D:
	return squad.get("members")[int(squad.get("controlled_index"))] as Node2D

## 循环 Q 直到目标角色成为主控。
func switch_to(squad: Node, role: String) -> void:
	for step: int in range(3):
		if str(controlled(squad).get("role_id")) == role:
			return
		await press(KEY_Q)

## 新开一局试玩并进入初始房，返回弹出的搜刮界面。
func enter_demo(state: Node, demo: Script) -> Node:
	state.call("reset_run")
	demo.call("prepare_run", state)
	check(change_scene_to_file(FIRST_ROOM) == OK, "demo start loads")
	await scene_changed
	return await settle_until_loot()

## 收尾：停音频后退出。
func finish() -> void:
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("DEMO_START checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _run() -> void:
	root.get_node("RoomFade").set("force_fade", true)
	var state: Node = root.get_node("GameState")
	var demo: Script = load(DEMO_BUILD) as Script
	var loot_ui: Node = await enter_demo(state, demo)
	check(bool(state.get("demo_run")) and bool(state.get("kingslayer_unlocked")) and not bool(state.get("skullshatterer_unlocked")), "demo run starts as the W/Kingslayer duo")
	check(bool(state.call("has_effect", "w", "surprise")), "W starts with 惊喜I")
	check(loot_ui != null, "opening loot pops up right after the story")
	if loot_ui == null:
		await finish()
		return
	var room: Node = current_scene
	var squad: Node = room.get_node("MainlineSquad")
	var gate: Node = room.get_node("LevelGate")
	check((squad.get("members") as Array).size() == 2, "two members in the initial room")
	check(paused, "opening loot pauses the room")
	check(bool(gate.get("gate_active")), "exit open after the story")
	check(str(room.get("practice_stage")) == "w_fire", "duo practice queued behind the loot")

	## 清单规格：10 源石锭、2 件互不重复藏品、2 次三选一 + 1 次四选一。
	var key: String = str(demo.get_script_constant_map()["OPENING_LOOT_KEY"])
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	var items: Array = rewards.call("items", key) as Array
	var ingots: int = 0
	var collectible_ids: Array[String] = []
	var sizes: Array[int] = []
	for item: Dictionary in items:
		match str(item["kind"]):
			"currency":
				ingots += int(item["amount"])
			"collectible":
				collectible_ids.append(str(item["collectible_id"]))
			"effect":
				sizes.append(int(item["size"]))
	check(ingots == 10, "opening loot holds 10 ingots: %d" % ingots)
	check(collectible_ids.size() == 2 and collectible_ids[0] != collectible_ids[1] and not collectible_ids.has("hot_water_kettle"), "two distinct pool collectibles: %s" % str(collectible_ids))
	check(str(sizes) == str([3, 3, 4]), "two three-picks then one four-pick: %s" % str(sizes))

	## 依次真实领取全部项目；效果候选数量与池尺寸一致。
	for item: Dictionary in items:
		var item_id: String = str(item["id"])
		if str(item["kind"]) == "effect":
			loot_ui.call("open_effect", item_id)
			var options: Array = rewards.call("effect_options", key, item_id) as Array
			check(options.size() == int(item["size"]), "effect pool %s offers %d candidates" % [item_id, options.size()])
			if not options.is_empty():
				loot_ui.call("choose_effect", options[0])
		else:
			loot_ui.call("claim_item", item_id)
	check(not bool(demo.call("opening_loot_pending")), "every opening item claimed")
	check(int(state.get("originium_ingots")) == 10, "wallet holds 10 ingots")
	check((state.get("collectibles") as Dictionary).size() == 2, "two collectibles owned")
	loot_ui.call("close_loot")
	await process_frame
	check(not paused, "closing the loot resumes the room")

	## 双人引导：W 射击 → Q 弑君者 → 挥刀与翻滚 → F 阵型 → 搜刮说明。
	await hold(&"shoot_right", 4)
	check(str(room.get("practice_stage")) == "ks_switch", "W fire advances to switch")
	await switch_to(squad, "kingslayer")
	await physics_frame
	check(str(room.get("practice_stage")) == "ks_attack", "switch to Kingslayer advances")
	await hold(&"shoot_right", 4)
	await press(KEY_SPACE)
	await physics_frame
	check(str(room.get("practice_stage")) == "formation", "slash and roll advance to formation")
	await press(KEY_F)
	await process_frame
	var hint: Label = room.get_node("UI").get_node_or_null("PracticeHint") as Label
	check(str(room.get("practice_stage")) == "done" and hint != null and hint.text.begins_with("搜刮"), "formation ends on the loot introduction")
	var route: RefCounted = (load("res://scene/world/early_floor_route.gd") as Script).new() as RefCounted
	check(bool(route.call("restore", state.get("early_floor_route_state"))) and str(gate.get("next_level_path")) == str((route.call("current_room") as Dictionary)["scene_path"]), "exit links the seeded second-floor route")

	## 同一存档再开一局：搜刮重新弹出，引导重新开始。
	loot_ui = await enter_demo(state, demo)
	check(loot_ui != null and str(current_scene.get("practice_stage")) == "w_fire", "next run shows the loot and the guide again")
	await finish()
