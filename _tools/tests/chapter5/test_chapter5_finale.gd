## ===== 第五层终局：深度剧情、终局房站位、全程演出、白屏结算与长按跳过 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_finale.gd
extends "res://_tools/tests/support/test_harness.gd"

const FINALE: String = "res://scene/chapter5/chapter5_finale.tscn"
const SUMMARY: String = "res://scene/run_summary.tscn"
const SAVE_ENDING_KEY: String = "run:ending"
var gs: Node = null ## GameState。
var misha_state: Script = null ## MishaState（运行时载入，避免先于单例编译）。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 假房间：只提供 _entry_stories 需要的路线深度。
func _stories_at(depth: int) -> Array[String]:
	var room: Node = (load("res://scene/chapter5/chapter5_room.gd") as Script).new() as Node
	var route: RefCounted = (load("res://scene/chapter5/chapter5_route.gd") as Script).new() as RefCounted
	route.set("depth", depth)
	room.set("route", route)
	room.set("room_id", "c5_normal_1")
	var stories: Array[String] = []
	stories.assign(room.call("_entry_stories") as Array)
	room.free()
	return stories

## 深度门槛：一房一段，错过的门槛由下一间补上，被夺后不再播米莎线。
func depth_cases() -> void:
	gs.call("reset_run")
	check(_stories_at(2).is_empty(), "no story before depth three")
	check(_stories_at(3) == ["chapter5_misha_doubt"], "depth three plays Misha's doubt")
	var seen: Dictionary = gs.get("campaign_dialogue_seen") as Dictionary
	seen["chapter5_misha_doubt"] = true
	check(_stories_at(4).is_empty(), "a played beat waits for the next threshold")
	check(_stories_at(6) == ["chapter5_doctor_shadow"], "depth five plays the doctor's shadow")
	seen["chapter5_doctor_shadow"] = true
	seen["chapter5_misha_choice"] = true
	check(_stories_at(9) == ["chapter5_bomb"], "the fixed shop plays W's bomb")
	gs.call("reset_run")
	check(_stories_at(9) == ["chapter5_misha_doubt"], "one story per room even when thresholds were skipped")
	misha_state.call("mark_taken")
	check(_stories_at(9).is_empty(), "a taken Misha ends the depth stories")
	gs.call("reset_run")

## 进入终局房并等待开场。
func enter() -> Node:
	change_scene_to_file(FINALE)
	await scene_changed
	for frame: int in range(4):
		await process_frame
	return current_scene

## 站位：博士一方全部在场，队友不进房，被夺的米莎站在离博士较远处。
func cast_cases() -> void:
	var room: Node = await enter()
	var cast: Node = room.get_node("Cast")
	for key: String in ["Doctor", "Chen", "Hoshiguma", "Exusiai", "Rhodes0", "Rhodes2", "Rhodes3", "Police1", "Police2"]:
		check(cast.get_node(key).get_node_or_null("Body") != null, "%s stands in the finale room" % key)
	check(cast.get_node_or_null("W") == null and cast.get_node_or_null("Kingslayer") == null and cast.get_node_or_null("Misha") == null, "no teammate walks beside Skullshatterer")
	check(cast.get_node("MishaTaken").get_node_or_null("Body") == null, "Misha is absent unless she was taken")
	check(str(room.get("phase")) == "intro", "the room opens on the entrance")
	misha_state.call("mark_taken")
	room = await enter()
	cast = room.get_node("Cast")
	var cell: Node2D = cast.get_node("MishaTaken") as Node2D
	check(cell.get_node_or_null("Body") != null and cell.global_position.distance_to((cast.get_node("Doctor") as Node2D).global_position) > 180.0, "a taken Misha stands away from the doctor")
	gs.call("reset_run")

## 演出走完整段，不需要任何输入：拦截、慢动作、特写、引爆，白屏进入胜利结算。
func show_cases() -> void:
	var room: Node = await enter()
	var cast: Node2D = room.get_node("Cast") as Node2D
	var chen: Node2D = cast.get_node("Chen") as Node2D
	var hoshiguma: Node2D = cast.get_node("Hoshiguma") as Node2D
	var chen_start: Vector2 = chen.global_position
	var hoshiguma_start: Vector2 = hoshiguma.global_position
	room.call("begin_run")
	var runner: Node2D = room.get("runner") as Node2D
	var bomb: Node2D = runner.get_node("Bomb") as Node2D
	check(bool(runner.get("running")) and bomb.visible and not bool(runner.get_node("Visual").get("weapon_visible")), "the run shows the bomb instead of the cannon")
	var start_x: float = runner.global_position.x
	var small: float = float(bomb.get("radius"))
	var ringing: AudioStreamPlayer = room.get_node("Tinnitus") as AudioStreamPlayer
	var quiet: float = ringing.volume_db
	check(ringing.playing and (ringing.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD, "the tinnitus starts with the run and loops")
	var seen: Dictionary = {}
	var lines: Dictionary = {}
	var tracers: int = 0
	var guard: int = 0
	while current_scene == room and guard < 2400 and str(room.get("phase")) != "blast":
		guard += 1
		seen[str(room.get("phase"))] = true
		lines[(room.get_node("Overlay/MishaShout") as Label).text] = true
		for child: Node in room.get_children():
			if child is Line2D:
				tracers += 1
		await physics_frame
	check(runner.global_position.x > start_x + 500.0, "Skullshatterer crosses the hall by himself")
	check(float(bomb.get("radius")) > small, "the bomb grows on the way")
	check(ringing.volume_db > quiet + 20.0, "the tinnitus swells with the approach")
	check(seen.has("run") and seen.has("slow") and room.find_child("DoctorCloseup", true, false) == null, "the run goes through slow motion straight to the blast")
	check(bomb.position.y > 0.0 and bomb.position.length() < 8.0, "the bomb sits at Skullshatterer's core, below the face")
	check(lines.has("米莎：快停下，不要！"), "Misha shouts during the slow motion")
	for thought: Array in room.get("THOUGHTS") as Array:
		check(lines.has(str(thought[1])), "Skullshatterer thinks: " + str(thought[1]))
	check(tracers > 0, "the doctor's side opens fire")
	check(chen.global_position != chen_start and hoshiguma.global_position != hoshiguma_start, "Chen and Hoshiguma move to intercept")
	check((cast.get_node("Doctor").get_node("Body") as Sprite2D).position == Vector2.ZERO, "the doctor never moves")
	await physics_frame
	check((runner.get_node("Visual") as CanvasItem).modulate == Color.BLACK, "the blast turns everyone into silhouettes")
	guard = 0
	while current_scene != null and current_scene.scene_file_path != SUMMARY and guard < 400:
		guard += 1
		await physics_frame
	check(current_scene != null and current_scene.scene_file_path == SUMMARY, "the white screen opens the run summary")
	var summary: Dictionary = root.get_node("SaveManager").get("pending_summary") as Dictionary
	check(bool(summary.get("victory", false)) and str(summary.get("ending", "")) == "skull_sacrifice", "the summary records the victory and its ending")
	await process_frame
	check(current_scene.find_child("Stamp", true, false) == null, "the ending has no stamp")
	var named: bool = false
	for label: Node in current_scene.find_children("*", "Label", true, false):
		named = named or (label as Label).text == "达成了结局：不可原谅"
	check(named, "the summary names the ending")
	check(not (gs.get("chapter4_events") as Dictionary).has(SAVE_ENDING_KEY), "the new run clears the ending mark")

## 看过的剧情长按 Enter 整段跳过，短按只加速当前句。
func skip_cases() -> void:
	gs.call("reset_run")
	var room: Node = await enter()
	var dialogue: Script = load("res://scene/systems/campaign_dialogue.gd") as Script
	dialogue.call("play_once", room, "chapter5_finale")
	await process_frame
	var host: Node = room.get_node("CampaignDialogue")
	host.set("_skippable", true)
	var press: InputEventKey = InputEventKey.new()
	press.keycode = KEY_ENTER
	press.physical_keycode = KEY_ENTER
	press.pressed = true
	Input.parse_input_event(press)
	await create_timer(0.2, true, false, true).timeout
	check(is_instance_valid(host) and not bool(host.get("_closed")), "a short press does not skip the scene")
	await create_timer(0.7, true, false, true).timeout
	var release: InputEventKey = press.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)
	check(bool((gs.get("campaign_dialogue_seen") as Dictionary).get("chapter5_finale", false)), "holding Enter skips the whole scene")
	room.queue_free()
	await process_frame

## 依次运行。
func _run() -> void:
	gs = root.get_node("GameState")
	misha_state = load("res://scene/squad/misha_state.gd") as Script
	depth_cases()
	await cast_cases()
	await show_cases()
	await skip_cases()
	gs.call("reset_run")
	if current_scene != null:
		current_scene.queue_free()
	for frame: int in range(6):
		await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(3.2, true, false, true).timeout
	misha_state = null
	print("CHAPTER5_FINALE_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
