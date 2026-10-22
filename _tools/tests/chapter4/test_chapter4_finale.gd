## ===== 最终Boss真实终局：开场、撤退、物理蓝门、真时间黑屏与键盘重开 =====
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
	check(bool(state.get("campaign_dialogue_seen").get("chapter4_boss_outro", false)), "retreat seen recorded by real completion")
	check(not paused and int(room.get_node("UI").get("_game_state")) != 4, "old VICTORY does not replace finale")
	var door: Node = finale.get("_gate")
	check(str(door.get("gate_id")) == "Blue5", "actual central Blue5 selected")
	check(str(door.get("_label").text) == "进入中央蓝门", "central blue-door guide visible")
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
	check(await _phase(finale, "continued"), "complete Misha dialogue reaches TBC")
	check(bool(state.get("campaign_dialogue_seen").get("chapter4_ending", false)), "ending seen recorded after both actual lines")
	check(room.find_child("ToBeContinued", true, false) != null, "TO BE CONTINUED actually rendered")
	check(int(room.get_node("UI").get("_game_state")) != 4, "VICTORY state remains unused at TBC")
	state.call("grant_effect", "w_attack")
	state.set("originium_ingots", 123)
	var accept: InputEventKey = InputEventKey.new()
	accept.keycode = KEY_ENTER
	accept.physical_keycode = KEY_ENTER
	accept.pressed = true
	Input.parse_input_event(accept)
	for frame: int in range(30):
		await _pump()
		if current_scene != room:
			break
	check(current_scene != room and current_scene.scene_file_path == "res://scene/run_summary.tscn", "actual keyboard Enter opens victory run summary")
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