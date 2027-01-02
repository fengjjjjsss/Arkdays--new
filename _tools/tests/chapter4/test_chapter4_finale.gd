## ===== 最终Boss真实终局：开场、撤退、物理蓝门、真时间黑屏、第五层初始房出口与键盘重开 =====
extends "res://_tools/tests/support/test_harness.gd"
var state: Node = null ## 实际GameState。
var physical_entries: int = 0 ## 真正Area2D进入计数。

## 等待autoload后开始。
func _initialize() -> void:
	_run.call_deferred()

## 保留失败上下文。
## 使用真实帧和真实时钟，不手工推进终局fade。
func _pump() -> void:
	await create_timer(0.02, true, false, true).timeout

## 等待真正状态机进入指定阶段，超时明确失败。
func _phase(finale: Node, target: String) -> bool:
	for frame: int in range(500):
		if str(finale.get("phase")) == target:
			return true
		await _pump()
	check(false, "phase timeout " + target + " got " + str(finale.get("phase")))
	return false

## 取得当前真实剧情对白面板，不通过seen标记跳过。
func _dialogue(room: Node) -> Node:
	var host: Node = room.get_node_or_null("CampaignDialogue")
	return host.get("_dialogue") if host != null else null

## 快进当前真实对白的一句话，完成信号仍由SquadDialogue发出。
func _advance(dialogue: Node) -> void:
	dialogue.call("_process", 30.0)
	await _pump()

## 物理信号计数证明主控确实进入Area2D。
func _entered(_body: Node) -> void:
	physical_entries += 1

## 依照完整Boss场景执行终局，并以实际键盘事件重新开始。
func _run() -> void:
	Engine.time_scale = 8.0
	state = root.get_node("GameState")
	state.call("reset_run")
	check(change_scene_to_file("res://scene/chapter4/chapter4_boss.tscn") == OK, "actual final Boss scene loads")
	for frame: int in range(12):
		await _pump()
	var room: Node = current_scene
	var finale: Node = room.get_node("Chapter4Finale")
	var battle: Node = room.get_node("WaveSpawner")
	var squad: Node = room.get_node("MainlineSquad")
	check(await _phase(finale, "intro"), "Boss intro reached")
	var dialogue: Node = _dialogue(room)
	check(dialogue != null, "real Boss intro dialogue exists")
	if dialogue == null:
		quit(1)
		return
	check(int(battle.get("_current_wave_index")) == -1, "first wave waits for complete intro")
	check((battle.get("bosses") as Array).is_empty(), "Boss actors wait for intro completion")
	check(str(dialogue.get("_name_label").text) == "陈", "actual intro speaker is Chen")
	check(dialogue.get("_portrait").texture != null, "Chen uses a real portrait texture")
	dialogue.call("_process", 0.8)
	var intro_lines: int = (dialogue.get("_lines") as Array).size()
	check(intro_lines == 4, "all four authored Boss intro lines")
	for index: int in range(intro_lines):
		check(int(battle.get("_current_wave_index")) == -1, "no wave before final intro line")
		await _advance(dialogue)
	check(await _phase(finale, "combat"), "complete intro starts combat")
	check(bool(state.get("campaign_dialogue_seen").get("chapter4_boss_intro", false)), "intro seen recorded after actual dialogue")
	check(int(battle.get("_current_wave_index")) == 0, "first wave starts exactly after intro")
	for wave: int in range(9):
		if bool(battle.get("completed")):
			break
		battle.call("force_complete_current_wave")
		await _pump()
	check(bool(battle.get("completed")) and bool(battle.get("final_defeated")), "actual seven-wave controller completes shared Boss finale")
	check(await _phase(finale, "outro"), "Boss completion enters retreat dialogue")
	dialogue = _dialogue(room)
	check(dialogue != null, "real retreat dialogue exists")
	if dialogue != null:
		var outro_lines: int = (dialogue.get("_lines") as Array).size()
		for index: int in range(outro_lines):
			check(room.get_node_or_null("FinaleEntrance") == null, "central entrance waits for complete retreat")
			await _advance(dialogue)
	check(await _phase(finale, "gate"), "complete retreat opens central entrance")
	for exit_gate: Node in room.get("exits"):
		check(not bool(exit_gate.get("gate_active")) and str(exit_gate.get("option_id")).is_empty(), "Boss room leaves only the central blue door")
	check(bool(state.get("campaign_dialogue_seen").get("chapter4_boss_outro", false)), "retreat seen recorded by real completion")
	var loot_ui: Node = room.get_node("Chapter4LootUI")
	var loot_key: String = str(room.get("loot_key"))
	var loot_items: Array = (load("res://scene/chapter4/chapter4_rewards.gd") as Script).call("items", loot_key) as Array
	check(str(loot_ui.get("phase")) == "list" and not loot_items.is_empty(), "Boss loot opens after the retreat dialogue")
	loot_ui.call("close_loot")
	await _pump()
	check(not paused and int(room.get_node("UI").get("_game_state")) != 4, "old VICTORY does not replace finale")
	var door: Node = finale.get("_gate")
	check(str(door.get("gate_id")) == "Blue5", "actual central Blue5 selected")
	check(bool(door.get("exit_open")) and door.find_children("*", "Label", true, false).is_empty(), "central blue-door guide visible")
	var members: Array = squad.get("members")
	var controlled: int = int(squad.get("controlled_index"))
	var main: Node2D = members[controlled] as Node2D
	var other: Node = members[(controlled + 1) % members.size()]
	finale.call("_on_entered", other)
	check(str(finale.get("phase")) == "gate", "noncontrolled teammate cannot trigger finale")
	var enemy_path: String = (load("res://scene/combat/enemy_paths.gd") as Script).call("scene_path", "enemy_basic")
	var enemy: Node = (load(enemy_path) as PackedScene).instantiate()
	room.add_child(enemy)
	finale.call("_on_entered", enemy)
	check(str(finale.get("phase")) == "gate", "real hostile actor cannot trigger finale")
	enemy.queue_free()
	var entrance: Area2D = room.get_node("FinaleEntrance") as Area2D
	entrance.body_entered.connect(_entered)
	squad.set_physics_process(false)
	main.set_physics_process(false)
	main.global_position = entrance.global_position + Vector2(0, 90)
	await physics_frame
	await physics_frame
	main.global_position = entrance.global_position
	check(await _phase(finale, "fade"), "controlled actor physically enters ending")
	check(physical_entries > 0, "real Area2D body_entered callback occurred")
	var abandoned: Array = (load("res://scene/chapter4/chapter4_rewards.gd") as Script).call("items", loot_key) as Array
	check(abandoned.all(func(entry: Dictionary) -> bool: return bool(entry["claimed"]) or bool(entry["abandoned"])), "entering the central gate abandons unclaimed Boss loot")
	var fade_started: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - fade_started < 900:
		await _pump()
	var black: ColorRect = finale.get("_black") as ColorRect
	check(black != null and black.color.a > 0.3 and black.color.a < 0.7, "two-second real fade has intermediate alpha despite timescale8")
	check(str(finale.get("phase")) == "fade", "fade remains unfinished at real midpoint")
	check(await _phase(finale, "misha"), "real fade reaches Misha")
	check(Time.get_ticks_msec() - fade_started >= 1800, "fade takes approximately two real seconds")
	check(is_equal_approx(black.color.a, 1.0), "Misha begins only on fully black screen")
	for frame: int in range(20):
		if _dialogue(room) != null:
			break
		await _pump()
	dialogue = _dialogue(room)
	check(dialogue != null, "real Misha dialogue exists")
	if dialogue != null:
		check(str(dialogue.get("_name_label").text) == "米莎", "ending actual speaker is Misha")
		check((dialogue.get("_lines") as Array).size() == 2, "Misha has exactly two authored lines")
		check(int(dialogue.get("layer")) > int(finale.get("_overlay").get("layer")), "Misha panel renders above black overlay")
		dialogue.call("_process", 0.8)
		await _advance(dialogue)
		check(str(finale.get("phase")) == "misha", "first Misha line cannot skip ending")
		await _advance(dialogue)
	(state.get("campaign_dialogue_seen") as Dictionary)["chapter5_start"] = true
	(state.get("campaign_dialogue_seen") as Dictionary)["guide_floor5_route"] = true
	## 终局节点随换房释放，只等待场景切换，不再读取旧节点。
	for frame: int in range(500):
		if current_scene != null and current_scene != room and current_scene.scene_file_path == "res://scene/chapter5/chapter5_start.tscn":
			break
		await _pump()
	check(bool(state.get("campaign_dialogue_seen").get("chapter4_ending", false)), "ending seen recorded after both actual lines")
	check(current_scene != null and current_scene.scene_file_path == "res://scene/chapter5/chapter5_start.tscn", "finale continues into floor five start room")
	room = current_scene
	var gate: Node2D = room.get_node("LevelGate") as Node2D
	for frame: int in range(500):
		if bool(gate.get("gate_active")):
			break
		await _pump()
	var start_squad: Node = room.get_node("MainlineSquad")
	check(bool(gate.get("gate_active")) and (start_squad.get("members") as Array).size() == 3, "floor five start opens its route exits with the carried trio")
	var start_route: Dictionary = state.get("floor5_route_state") as Dictionary
	check(int(start_route.get("depth", -1)) == 0 and (start_route.get("visited", []) as Array) == ["c5_start"], "floor five route starts at its start room")
	var first_choice: String = str(gate.get("option_id"))
	var first_path: String = str(gate.get("next_level_path"))
	var leader: Node2D = (start_squad.get("members") as Array)[int(start_squad.get("controlled_index"))] as Node2D
	leader.global_position = gate.global_position
	for frame: int in range(300):
		if current_scene != null and current_scene != room and current_scene.scene_file_path == first_path:
			break
		await _pump()
	check(current_scene != null and current_scene.scene_file_path == first_path and str(current_scene.get("room_id")) == first_choice, "walking into a start exit enters the chosen floor five room")
	check(current_scene != null and not bool(current_scene.get("standalone_preview")) and int(state.get("current_level_index")) == 37, "first floor five room runs on the formal route")
	## 沿当前路线一路走到Boss深度，进入博士关底后攻陷全部蓝门，博士败退后走进中央蓝门到终局房。
	var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
	check(bool(route.call("restore", state.get("floor5_route_state"))), "saved floor five route restores")
	while int(route.get("depth")) < int(route.call("room_count")) - 1:
		var options: Array = route.call("choices")
		check(not options.is_empty() and bool(route.call("choose", str((options[0] as Dictionary)["id"]))), "route advances by an offered choice")
		if options.is_empty():
			break
	state.set("floor5_route_state", route.call("capture"))
	check(change_scene_to_file("res://scene/chapter5/chapter5_boss.tscn") == OK, "load floor five Boss arena")
	await scene_changed
	room = current_scene
	for frame: int in range(30):
		await _pump()
	check(room.find_child("Chapter4Placeholder", true, false) == null and not bool(room.get("standalone_preview")), "floor five Boss arena runs the doctor battle on the route")
	var briefing: Node = room.get_node_or_null("CampaignDialogue")
	if briefing != null:
		briefing.call("_on_dialogue_finished")
	for frame: int in range(4):
		await _pump()
	var doctor_battle: Node = room.get_node("WaveSpawner")
	if int(doctor_battle.get("_current_wave_index")) < 0:
		doctor_battle.call("_start_next_wave")
	var guard: int = 0
	while float(doctor_battle.get("battle_time")) < float(doctor_battle.get("opening_hostile_delay")) + 0.1 and guard < 2000:
		await _pump()
		guard += 1
	for blue_door: Node in room.get("door_list"):
		var serial: int = 700000 + blue_door.get_instance_id() % 1000 * 100
		while bool(blue_door.get("initial_blue")) and not bool(blue_door.get("captured")):
			serial += 1
			blue_door.call("accept_support", serial)
	for frame: int in range(6):
		await _pump()
	check(bool(doctor_battle.get("completed")) and str(doctor_battle.get("completion_reason")) == "doctor", "capturing every blue gate defeats the doctor")
	var ending: Node = null
	for frame: int in range(200):
		ending = room.get_node_or_null("Chapter4Finale")
		var outro: Node = room.get_node_or_null("CampaignDialogue")
		if outro != null:
			outro.call("_on_dialogue_finished")
		if ending != null and str(ending.get("phase")) == "gate":
			break
		await _pump()
	check(ending != null and str(ending.get("phase")) == "gate", "defeating the doctor opens the central blue gate")
	check(room.find_child("ToBeContinued", true, false) == null, "TO BE CONTINUED is gone from the doctor ending")
	check(int(room.get_node("UI").get("_game_state")) != 4, "VICTORY state remains unused at the central gate")
	state.call("grant_effect", "w_attack")
	state.set("originium_ingots", 123)
	var boss_squad: Node = room.get_node("MainlineSquad")
	var boss_leader: Node2D = (boss_squad.get("members") as Array)[int(boss_squad.get("controlled_index"))] as Node2D
	boss_leader.global_position = (room.get_node("FinaleEntrance") as Node2D).global_position
	for frame: int in range(400):
		await _pump()
		if current_scene != room:
			break
	check(current_scene != null and current_scene.scene_file_path == "res://scene/chapter5/chapter5_finale.tscn", "walking into the central gate opens the finale room")
	current_scene.call("begin_run")
	current_scene.call("detonate")
	for frame: int in range(400):
		await _pump()
		if current_scene != null and current_scene.scene_file_path == "res://scene/run_summary.tscn":
			break
	check(current_scene != null and current_scene.scene_file_path == "res://scene/run_summary.tscn", "the bomb's white screen opens the victory run summary")
	var summary: Dictionary = root.get_node("SaveManager").get("pending_summary") as Dictionary
	check(bool(summary.get("victory", false)) and int(summary.get("ingots", 0)) == 123, "summary captures victory and run currency before reset")
	check((state.get("campaign_dialogue_seen") as Dictionary).is_empty(), "new run clears all dialogue seen")
	check((state.get("role_effect_levels") as Dictionary).is_empty() and int(state.get("originium_ingots")) == 0, "new run clears growth and currency")
	print("CHAPTER4_FINALE_RESULT checks=%d failures=%d physical_entries=%d" % [checks, failures, physical_entries])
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